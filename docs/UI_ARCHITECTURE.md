# UI Architecture

This project owns visual UI in Roblox Studio. Rojo owns only the runtime
scripts under `StarterGui.UIRuntime`; it must not overwrite authored UI
instances.

## Authoritative Roots

Read `game.StarterGui` in the active Studio Place before changing UI.

```text
StarterGui
├─ UIFullscreen       # non-interactive full-screen backgrounds/transitions
├─ UIRoot             # ordinary interactive UI
│  ├─ Persistent       # HUD that survives scene/window changes
│  ├─ Scene            # scene-scoped presentation
│  ├─ Windows          # exclusive windows
│  └─ Overlay          # modal, mask, and guided interaction layers
├─ Notifications      # queued notifications; independent lifecycle
├─ ToolTips           # pointer-following hover windows
└─ UIRuntime          # Rojo-managed ScreenGui, scripts only, ResetOnSpawn=false
```

A project may carry an additional read-only migration archive root for legacy
assets it has not yet triaged. It is never an active root: do not edit, move, or
activate anything there unless a migration step explicitly names it. List any
such root, and the extra roots a project actually authors, in this file's
project-local region.

The owner may also designate a draft root for AI-authored UI. Build new or
restyled views there until the owner approves them. Like an archive root, it is
not active: the Controller does not bind it, and views move to a formal root
under the Migration Rule. Owner approval of a draft view covers both its move
to a formal root and the removal of any `Temporary Build By AI` marker inside
it. Keep the draft root disabled when nobody is inspecting it, so it never
renders over live UI during Play.

## ScreenGui Policy

| Root | ScreenInsets | ClipToDeviceSafeArea | ZIndexBehavior | DisplayOrder |
| --- | --- | --- | --- | --- |
| `UIFullscreen` | `None` | `false` | `Sibling` | `0` |
| `UIRoot` | `DeviceSafeInsets` | `true` | `Sibling` | `10` |
| `Notifications` | `DeviceSafeInsets` | `true` | `Sibling` | `50` |
| `ToolTips` | `DeviceSafeInsets` | `true` | `Sibling` | `60` |

`UIFullscreen` may contain only non-interactive backgrounds and transitions.
Interactive content uses `DeviceSafeInsets`. Use sibling layers inside `UIRoot`
instead of making a child render behind its parent. Use `DisplayOrder` for
ordering between ScreenGuis; do not use Global ZIndex as the project default.
UIRuntime is a ScreenGui only to provide a non-resetting runtime container; it
must contain scripts and modules, not authored visual UI. Its DisplayOrder is 5
and it uses DeviceSafeInsets with Sibling behavior.

Full-bleed dimmers and flashes that must cover the device — including areas
`UIRoot` clips with `DeviceSafeInsets` — belong in `UIFullscreen`, not `UIRoot`.

## View Policies

Every managed view belongs to exactly one policy:

- `Persistent`: visible by default and preserved by `SetScene` and Window changes.
- `Scene`: visible only when its registered scene key is active.
- `Window`: exclusive view managed by the Window stack.
- `Overlay`: modal, mask, or guide layer independent from Notifications.
- `Transient`: short-lived feedback such as a Tooltip or notification.

The `UIKind` attribute may mirror the policy for Studio inspection. The folder
location remains the primary ownership signal.

## UIController Contract

`StarterGui.UIRuntime.uiController` is the only UI interaction entry point.
It may depend on Roblox services, authored UI roots, and generic shared utility
modules. Optional audio is injected with `SetAudioAdapter`; optional backpack
visibility is injected with `SetBackpackAdapter`. No gameplay system or backpack
module may be required.

The public method list lives in `uiController.lua` itself and is the only
authoritative source; do not maintain a copy here, because a hand-copied list
drifts. The behaviors that constrain callers are:

- `SetScene` never hides Persistent views.
- Windows are idempotently closable and may restore the previous stack entry.
- Opening any Window asks the backpack adapter for `SetEnabled(false)`; closing
  the last Window or calling `SetScene` asks for `SetEnabled(true)`. That only
  clears the window hide reason — a project may hold other hide reasons, and the
  backpack stays hidden until every reason is clear.
- Notifications remain independent of scene/window state.
- ToolTips keep one active pointer-following instance and clean up on leave,
  touch end, or source destruction.
- Runtime-created views must call `RegisterView` explicitly and unregister when
  destroyed.

Common package entry points belong directly under `ReplicatedStorage.Packages`;
a bundled UI library is required through its indexed entry module rather than a
copy under `ReplicatedStorage`.

## View IDs

Static views use path IDs generated from their semantic container:

```text
<Policy>.<Leaf>            -- e.g. Windows.Settings, Persistent.StoreButton
```

The Controller registry is the only runtime lookup source. It does not fall
back to searching folders. Legacy short IDs remain temporarily supported only
when the leaf name resolves to exactly one registered view of the expected
policy; ambiguous names are rejected and must be replaced with a path ID.

Leaf path IDs and prefab names are not inventoried here; they move as screens
are added and renamed. Read `game.StarterGui` in the open Place and the Luau
that binds those instances.

## Button Contract

Use `BindButton` for every authored action. `Activated` is the semantic action;
MouseEnter/Leave, InputBegan/Ended, gamepad selection, visual scale, sound, and
cooldown are presentation behavior managed by the Controller. Do not connect
`MouseButton1Click` or hover events directly from feature UI code.

## AI Workflow

1. Confirm the Studio ID with `list_roblox_studios` and select the Place this
   project is bound to. Do not take the ID from this document or from memory: an
   unrelated Place is often open in the same Studio session.
2. Inspect `game.StarterGui` and the relevant formal root.
3. Read this document, the Controller API, and FRAMEWORK §8 rules 26 and 28
   before editing or creating UI.
4. Classify a new view as Persistent, Scene, Window, Overlay, or Transient, and
   bind its actions per the Button Contract.
5. Inspect the resulting Studio tree. When the change adds a view or alters
   layout, size, stroke, or text, check it with `StudioDeviceSimulatorService`
   on a low-end narrow phone, a notched phone (plus portrait when
   `ScreenOrientation` allows it), a 4:3 tablet, and a 16:9 desktop. Test bounds
   and overlap from `AbsolutePosition`/`AbsoluteSize`, capture each device with
   `screen_capture`, and finish with `StopSimulationAsync()`. Then run a Play
   smoke check for lifecycle and SafeArea behavior; a change limited to color,
   image, or binding needs only that smoke check.

## Generated Icon Assets

Generate the icons of one UI set together on a single sheet: an evenly spaced
grid on a flat background with one art direction and outline weight, so the set
stays consistent. Cut each cell with background removal that floods from the
cell edges, remove enclosed holes only where the design has them, and crop to
the content bounds plus a margin of a few pixels so the image fills its frame
when resized in game. Review every crop on a dark checkerboard sheet for halos
and missed holes before uploading.

## Migration Rule

Migrate one named asset out of a migration archive only after assigning its
policy, target root, SafeArea behavior, and Controller entry point. Unconfirmed
legacy assets stay where they are.

<!-- project-local:begin -->
## Flip A Coin UI Baseline

- 当前 Studio 运行时根已按规范迁移至 `StarterGui.UIFullscreen`（`DisplayOrder = 0`, `None`, `BackdropDim`）、`StarterGui.UIRoot`（`DisplayOrder = 10`, `DeviceSafeInsets`, `Sibling`，含 `Persistent/TopNav`、`Scene/CoinFlipHUD`、`Windows/{Collection, Boosts, Rebirth, Profile, Settings}`、`Overlay/{Mask, RippleTemplate, GuidePrompt, UnlockBanner, FirstMultiCoinBanner}`）、`StarterGui.Notifications`（`DisplayOrder = 50`, `DeviceSafeInsets`, `Sibling`，纯 Scale 居中定位在 `TopNav` 下方避让顶部按钮与 `TopLeft`）、`StarterGui.ToolTips`（`DisplayOrder = 60`, `DeviceSafeInsets`, `Sibling`）、`StarterGui.UIRuntime`（`DisplayOrder = 5`, `DeviceSafeInsets`, `Sibling`, Rojo 同步脚本容器）与头顶模板 `StarterGui.Templates`。活动 UI 根全面采用纯 `Scale` 布局（`Offset = 0`，配合 `UIAspectRatioConstraint`、`UIListLayout`、`UIGridLayout`、`RelativeYY`/`RelativeXX` 与 `UIStroke.StrokeSizingMode = ScaledSize`），已移除全部 `ResponsiveScale`（`UIScale`）与运行时尺寸/位置像素覆写，严格遵守 `FRAMEWORK` Rule 26（0 `UITextSizeConstraint`，响应式文本保持 `TextScaled = true` 与 `TextWrapped = true`），实现 Studio Edit 与 Play 所见即所得。
- 旧 `StarterGui.Main` 回滚快照已由 Owner 从 Studio Place 移除；运行时仅使用上述权威 UI 根（`UIFullscreen`、`UIRoot`、`Notifications`、`ToolTips`、`UIRuntime`、`Templates`）。
- `StarterGui.UIRuntime.uiController` 为唯一 UI 交互控制器（零玩法系统 require，由 `uiClient.client.lua` 注入音频适配器），统一管理 `BindButton`（`Activated`）、视图注册表、互斥窗口栈、全屏与安全区遮罩、单频道优先级通知（与 `GoalBar` 上下分行显示、互不遮挡）、单实例视口安全 `OneLineTip`、无压暗居中 1:1 正圆 `SetGuideButton` 光环与手柄焦点管理。
<!-- project-local:end -->
