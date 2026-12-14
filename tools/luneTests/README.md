# Lune tests

Optional deterministic Luau regression for real `src` modules. Not a runtime dependency.

## Run

Install Lune 0.11+ separately. From the repository root:

```bash
lune run tools/luneTests/run.luau
```

If Lune is absent, record `Not Verified` and ask the owner to run the command. Do not install it from an agent session.

The [coinflip presets spec](specs/coinflip_presets.spec.luau) checks Flip A Coin's core economy/probability/rebirth invariants without freezing editable tuning literals.

## Add a spec

Create `specs/<name>.spec.luau`:

```lua
local h = require("../harness")
local suite = h.newSuite("MyModule")
local Module = h.load("src/ReplicatedStorage/Systems/MyModule/init.lua", h.env({
	services = { ReplicatedStorage = { configs = { Keys = {} } } },
}))
suite:check(Module.PureFunction(1) == 2, "expected 2")
return suite:finish()
```

`h.env` supplies `game`, `workspace`, `task`, `Vector3`, `CFrame`, `Color3`, `UDim2`, `Enum`, `warn`, `typeof`; override any of them per spec. `h.signal()` is a minimal Connect/Fire signal.

## Rules

- Load the real module with `@lune/fs` + `@lune/luau`; never copy production logic into a spec.
- Mock only external boundaries; test pure calculations, economy rules, state transitions and validation.
- Do not test Instances, UI, Streaming, network, profiles or Studio timing here; use `StudioTestBridge` / `SystemMgrRegression` / `TestSystem`.
- Do not freeze editable catalog sizes or balance literals; assert invariants and boundaries.
- Never call `RunTransitionMatrix`/`Validate` from production `Init`; specs call them explicitly.
- `tools/luneTests` is outside Rojo source roots and must not be mapped into the game.
