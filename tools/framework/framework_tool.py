#!/usr/bin/env python3
"""framework_tool.py - rule sync and framework static checks for SystemMgr projects.

One file, Python 3.8+ standard library only. Runs from a project root:

  python tools/framework/framework_tool.py framework-check [--include-unregistered] [--strict-activation] [--json]
  python tools/framework/framework_tool.py find_tool {stylua,selene}
  python tools/framework/framework_tool.py check
  python tools/framework/framework_tool.py sync [--dry-run]
  python tools/framework/framework_tool.py init-central [--only TARGET ...] [--force] [--dry-run]

Sync commands read the project's .rules-sync.json:

  centralRoot        sibling CentralRules checkout
  centralBaseline    CentralRules commit the project snapshot was taken from
  approvedLocalDiffs [{"target": ..., "reason": ...}] project-owned deviations
  files              [{"source": ..., "target": ...}] managed files

`check` classifies every managed file against the adopted baseline, not just
the current upstream file:

  in-sync           project equals current CentralRules content
  upstream-updated  project equals the baseline; CentralRules moved on (INFO)
  approved-local    project differs and the deviation is listed (INFO)
  local-drift       project differs and nothing approves it (FAIL)

Comparison is LF-normalized and ignores trailing newlines. Text between the
HTML comments `project-local:begin` and `project-local:end` (see LOCAL_BEGIN /
LOCAL_END) is project-owned: `check` strips it before comparing, `sync`
re-appends it after overwriting, and `init-central` never copies it. Keep local
regions at the end of a file.

`sync` copies bytes verbatim, backs up any overwritten target that differs, and
supports --dry-run. `init-central` refuses to overwrite an existing CentralRules
file without --force and refuses content that still names the project directory.

framework-check reports violations as `[rule] path:line message` and exits 1; a
clean run prints PASS and exits 0. A project may list path regexes in
.framework-ignore (one per line, # comments); matching findings are reported as
INFO instead of FAIL, for residue the owner has explicitly decided to keep. A
pattern may append `:LINE` to target one exact finding (e.g.
`Systems[\\/]Foo[\\/]init\\.lua:42`). The format step runs selene as a hard gate
(errors fail; warnings allowed) and stylua as advisory INFO (style/version skew
and missing binaries never fail the run).
"""

import argparse
import glob
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

SYSTEMS_DIR = os.path.join("src", "ReplicatedStorage", "Systems")
SYSTEM_MGR = os.path.join(SYSTEMS_DIR, "SystemMgr.lua")
CONFIG = ".rules-sync.json"
IGNORE_FILE = ".framework-ignore"
TEMPLATE_CONFIG = os.path.join("templates", "rules-sync.json")
LIFECYCLE = {"Init", "PlayerAdded", "PlayerRemoving"}
# Assembled so this file never contains the literal markers itself (it is a
# managed file and would otherwise strip its own source during comparison).
LOCAL_BEGIN = "<!-- " + "project-local:begin" + " -->"
LOCAL_END = "<!-- " + "project-local:end" + " -->"
LOCAL_REGION = re.compile(
    re.escape(LOCAL_BEGIN) + r".*?" + re.escape(LOCAL_END) + r"[ \t]*\r?\n?", re.S
)


def read_text(path):
    with open(path, "r", encoding="utf-8", errors="replace") as handle:
        return handle.read()


def norm(text):
    return text.replace("\r\n", "\n").replace("\r", "\n").lstrip("\ufeff")


def same_text(left, right):
    return norm(left).rstrip("\n") == norm(right).rstrip("\n")


def line_of(text, index):
    return text.count("\n", 0, index) + 1


def strip_local_regions(text):
    """Returns (text without project-local regions, [region texts in order])."""
    regions = [match.group(0).rstrip("\r\n") for match in LOCAL_REGION.finditer(text)]
    stripped = LOCAL_REGION.sub("", text)
    return stripped, regions


def load_ignores():
    """Path regexes from .framework-ignore; matching findings are INFO, not FAIL."""
    if not os.path.isfile(IGNORE_FILE):
        return []
    patterns = []
    for raw in read_text(IGNORE_FILE).splitlines():
        line = raw.strip()
        if line and not line.startswith("#"):
            patterns.append(re.compile(line))
    return patterns


def load_sync_config():
    if not os.path.isfile(CONFIG):
        raise SystemExit("missing rules sync config: %s" % CONFIG)
    # utf-8-sig tolerates a BOM (PowerShell 5.1 writes one with -Encoding UTF8).
    with open(CONFIG, "r", encoding="utf-8-sig") as handle:
        raw = json.load(handle)
    approved = {}
    for entry in raw.get("approvedLocalDiffs", []):
        approved[os.path.normpath(entry["target"])] = entry.get("reason", "")
    return {
        "files": raw["files"],
        "centralRoot": raw.get("centralRoot", "../_central-rules"),
        "centralBaseline": raw.get("centralBaseline"),
        "approvedLocalDiffs": approved,
    }


def git_show(repo_root, commit, rel_path):
    """Returns (text, None) for rel_path at commit, or (None, reason)."""
    if not commit:
        return None, "no centralBaseline recorded"
    git_path = rel_path.replace(os.sep, "/")
    try:
        result = subprocess.run(
            ["git", "-C", repo_root, "show", "%s:%s" % (commit, git_path)],
            capture_output=True, text=True, encoding="utf-8", errors="replace",
        )
    except OSError as error:
        return None, "git unavailable: %s" % error
    if result.returncode != 0:
        detail = (result.stderr or "").strip().splitlines()
        return None, "baseline %s has no %s%s" % (
            commit, git_path, ": %s" % detail[0] if detail else "")
    return result.stdout, None


def evaluate_sync(config):
    """Classifies every managed file. Returns a list of result dicts."""
    central_root = config["centralRoot"]
    baseline = config["centralBaseline"]
    approved = config["approvedLocalDiffs"]
    results = []
    for entry in config["files"]:
        source = os.path.normpath(os.path.join(central_root, entry["source"]))
        target = os.path.normpath(entry["target"])
        result = {"target": entry["target"], "source": entry["source"], "detail": ""}
        results.append(result)
        if not os.path.isfile(source):
            result["status"] = "missing-central"
            continue
        if not os.path.isfile(target):
            result["status"] = "missing-project"
            continue
        project_text, regions = strip_local_regions(read_text(target))
        central_text = read_text(source)
        notes = []
        if regions:
            notes.append("%d project-local region(s) stripped" % len(regions))
        if same_text(project_text, central_text):
            result["status"] = "in-sync"
            baseline_text, _reason = git_show(central_root, baseline, entry["source"])
            if baseline_text is not None and not same_text(baseline_text, central_text):
                notes.append("matches upstream working tree, ahead of centralBaseline")
            result["detail"] = "; ".join(notes)
            continue
        baseline_text, reason = git_show(central_root, baseline, entry["source"])
        if baseline_text is not None and same_text(project_text, baseline_text):
            result["status"] = "upstream-updated"
            result["detail"] = "project equals baseline %s; CentralRules changed since" % baseline
        elif target in approved:
            result["status"] = "approved-local"
            result["detail"] = approved[target] or "approved in .rules-sync.json"
        else:
            result["status"] = "local-drift"
            notes.append(
                "differs from CentralRules and is not approved"
                if baseline_text is not None
                else "differs from CentralRules; %s" % reason
            )
            result["detail"] = "; ".join(notes)
    return results


def template_targets(central_root):
    path = os.path.join(central_root, TEMPLATE_CONFIG)
    if not os.path.isfile(path):
        return None
    with open(path, "r", encoding="utf-8-sig") as handle:
        template = json.load(handle)
    return [os.path.normpath(entry["target"]) for entry in template.get("files", [])]


def coverage_lines(config):
    managed = [os.path.normpath(entry["target"]) for entry in config["files"]]
    lines = ["managed files: %d" % len(managed)]
    listed = template_targets(config["centralRoot"])
    if listed is None:
        lines.append("template list: %s not found; coverage not compared" % TEMPLATE_CONFIG)
        return lines
    not_managed = [path for path in listed if path not in managed]
    extra = [path for path in managed if path not in listed]
    if not_managed:
        lines.append("template-listed but not managed here (no check protects them): %s"
                     % ", ".join(not_managed))
    if extra:
        lines.append("managed here but not in the template list: %s" % ", ".join(extra))
    if not not_managed and not extra:
        lines.append("managed list matches %s" % TEMPLATE_CONFIG)
    return lines


FAIL_STATUSES = {"missing-central", "missing-project", "local-drift"}


def find_lua_files(directory):
    result = []
    for root, _dirs, files in os.walk(directory):
        for name in files:
            if name.endswith((".lua", ".luau")):
                result.append(os.path.join(root, name))
    return sorted(result)


def parse_registry():
    if not os.path.isfile(SYSTEM_MGR):
        raise SystemExit("cannot find %s - unable to parse registry" % SYSTEM_MGR)
    text = read_text(SYSTEM_MGR)
    names = re.findall(r"^\s*([A-Za-z_]\w*)\s*=\s*require\(\s*Replicated\.Systems\.", text, re.M)
    if not names:
        raise SystemExit("unable to parse registry entries from %s" % SYSTEM_MGR)
    return names


def system_dirs():
    if not os.path.isdir(SYSTEMS_DIR):
        raise SystemExit("missing systems directory: %s" % SYSTEMS_DIR)
    return sorted(
        name for name in os.listdir(SYSTEMS_DIR)
        if os.path.isdir(os.path.join(SYSTEMS_DIR, name))
    )


def scope_files(registry, include_unregistered):
    active = []
    extra = []
    for name in system_dirs():
        files = find_lua_files(os.path.join(SYSTEMS_DIR, name))
        if name in registry:
            active.extend(files)
        else:
            extra.extend(files)
    active.append(SYSTEM_MGR)
    if include_unregistered:
        return active + extra, set(active)
    return active, set(active)


class Findings(object):
    def __init__(self):
        self.records = []
        self.infos = []
        self.ignores = load_ignores()

    def fail(self, rule, path, line, message):
        # Ignore patterns may target a path alone or one exact `path:line`.
        haystack = "%s:%s %s" % (path, line, message)
        if any(pattern.search(haystack) for pattern in self.ignores):
            self.infos.append({
                "id": rule, "path": path, "line": line,
                "message": message + " (ignored by .framework-ignore)",
                "severity": "INFO",
            })
            return
        self.records.append({
            "id": rule, "path": path, "line": line,
            "message": message, "severity": "FAIL",
        })

    def info(self, rule, path, line, message):
        self.infos.append({
            "id": rule, "path": path, "line": line,
            "message": message, "severity": "INFO",
        })

    def print_all(self, as_json):
        if as_json:
            print(json.dumps(self.records + self.infos, ensure_ascii=False, indent=2))
            return
        for record in self.records:
            print("[%s] %s:%s %s" % (record["id"], record["path"], record["line"], record["message"]))
        for record in self.infos:
            print("[%s/INFO] %s:%s %s" % (record["id"], record["path"], record["line"], record["message"]))
        if not self.records and not self.infos:
            print("PASS")
        elif not self.records:
            print("PASS (informational findings above)")

    @property
    def failed(self):
        return len(self.records) > 0


def check_registry(findings, registry, strict_activation):
    unregistered = [name for name in system_dirs() if name not in registry]
    for name in unregistered:
        path = os.path.join(SYSTEMS_DIR, name)
        message = "directory exists but is not in the SystemMgr registry"
        if strict_activation:
            findings.fail("registry", path, 1, message)
        else:
            findings.info("registry", path, 1, message)
    if not unregistered:
        findings.info("registry", SYSTEM_MGR, 1, "every Systems/ directory is registered")


def is_comment_line(lines, line_no):
    return lines[line_no - 1].lstrip().startswith("--")


def check_dangling_refs(findings, files, registry, active_files):
    dirs = set(system_dirs())
    pattern = re.compile(r"SystemMgr\.systems\.([A-Za-z_]\w*)")
    for path in files:
        text = read_text(path)
        lines = text.split("\n")
        for match in pattern.finditer(text):
            line_no = line_of(text, match.start())
            if is_comment_line(lines, line_no):
                continue
            name = match.group(1)
            if name in registry:
                continue
            if name in dirs:
                message = "SystemMgr.systems.%s references an unregistered system" % name
            else:
                message = "SystemMgr.systems.%s references a system that does not exist" % name
            if path in active_files:
                findings.fail("dangling-ref", path, line_no, message)
            else:
                findings.info("dangling-ref", path, line_no, message + " (inactive scope)")


def check_dangling_requires(findings, files, active_files):
    pattern = re.compile(
        r"require\(\s*Replicated(?:Script)?(?:Storage)?\.Systems\.([A-Za-z_]\w*)(?:\.([A-Za-z_]\w+))?\s*\)"
    )
    for path in files:
        text = read_text(path)
        lines = text.split("\n")
        for match in pattern.finditer(text):
            line_no = line_of(text, match.start())
            if is_comment_line(lines, line_no):
                continue
            system, module = match.group(1), match.group(2)
            candidates = []
            if module:
                candidates.append(os.path.join(SYSTEMS_DIR, system, module + ".lua"))
                candidates.append(os.path.join(SYSTEMS_DIR, system, module, "init.lua"))
            else:
                candidates.append(os.path.join(SYSTEMS_DIR, system, "init.lua"))
                candidates.append(os.path.join(SYSTEMS_DIR, system + ".lua"))
            exists = any(
                os.path.isfile(candidate) or os.path.isfile(candidate + "u")
                for candidate in candidates
            )
            if not exists:
                message = "require points at missing module %s" % match.group(0)
                if path in active_files:
                    findings.fail("dangling-require", path, line_no, message)
                else:
                    findings.info("dangling-require", path, line_no, message + " (inactive scope)")


def extract_string_list(text, key):
    """Extracts the quoted strings of the first `key = { ... }` literal in text."""
    match = re.search(r"\b" + re.escape(key) + r"\s*=\s*\{", text)
    if not match:
        return None
    brace = text.find("{", match.start())
    depth = 0
    end = brace
    while end < len(text):
        char = text[end]
        if char == "{":
            depth += 1
        elif char == "}":
            depth -= 1
            if depth == 0:
                break
        end += 1
    body = text[brace + 1:end]
    return re.findall(r'"([^"]+)"', body)


def indirect_assignment(text, key):
    """Returns the identifier when `key = Some.Identifier` (not a table literal)."""
    match = re.search(r"\b" + re.escape(key) + r"\s*=\s*([A-Za-z_][\w.]*)\s*,?\s*$", text, re.M)
    return match.group(1) if match else None


def check_remote_contract(findings, files, registry):
    method_pattern = re.compile(r"function\s+\w+[:.](\w+)\s*\(")
    for name in registry:
        path = os.path.join(SYSTEMS_DIR, name, "init.lua")
        if not os.path.isfile(path):
            continue
        text = read_text(path)
        local_only = extract_string_list(text, "localOnlyMethods")
        remote_methods = extract_string_list(text, "RemoteMethods")
        client_to_server = extract_string_list(text, "ClientToServer")
        server_to_client = extract_string_list(text, "ServerToClient")
        defined = set(method_pattern.findall(text))

        if remote_methods is None:
            indirect = indirect_assignment(text, "RemoteMethods")
            if indirect:
                findings.info(
                    "remote-contract", path, line_of(text, text.find("RemoteMethods")),
                    "RemoteMethods = %s is not statically checked; runtime validateRemoteContract "
                    "enforces it at Start()" % indirect,
                )
            else:
                findings.info(
                    "remote-contract", path, 1,
                    "no RemoteMethods literal found; runtime validateRemoteContract decides",
                )

        def check_list(entries, label):
            if entries is None:
                return
            seen = set()
            for method in entries:
                if method in seen:
                    findings.fail(
                        "remote-contract", path, line_of(text, text.find('"%s"' % method)),
                        "duplicate %s entry %s" % (label, method),
                    )
                    continue
                seen.add(method)
                if method in LIFECYCLE:
                    findings.fail(
                        "remote-contract", path, line_of(text, text.find('"%s"' % method)),
                        "lifecycle method %s cannot be in %s" % (method, label),
                    )
                if method not in defined:
                    findings.fail(
                        "remote-contract", path, line_of(text, text.find('"%s"' % method)),
                        "declared %s method %s is not defined" % (label, method),
                    )

        check_list(local_only, "localOnlyMethods")
        check_list(client_to_server, "ClientToServer")
        check_list(server_to_client, "ServerToClient")
        if remote_methods is not None and (client_to_server is None or server_to_client is None):
            missing = []
            if client_to_server is None:
                missing.append("ClientToServer")
            if server_to_client is None:
                missing.append("ServerToClient")
            findings.fail(
                "remote-contract", path, 1,
                "RemoteMethods must declare %s" % " and ".join(missing),
            )
        if local_only is not None:
            for entry in local_only:
                if client_to_server and entry in client_to_server:
                    findings.fail(
                        "remote-contract", path, line_of(text, text.find('"%s"' % entry)),
                        "localOnlyMethods method %s is also ClientToServer" % entry,
                    )
                if server_to_client and entry in server_to_client:
                    findings.fail(
                        "remote-contract", path, line_of(text, text.find('"%s"' % entry)),
                        "localOnlyMethods method %s is also ServerToClient" % entry,
                    )


def check_rule_25(findings, files, active_files):
    pattern = re.compile(r"while\s+true\s+do")
    for path in files:
        text = read_text(path)
        lines = text.split("\n")
        for match in pattern.finditer(text):
            line_no = line_of(text, match.start())
            if is_comment_line(lines, line_no):
                continue
            message = "busy loop; use ScheduleModule.AddSchedule instead (FRAMEWORK 8.6 rule 25)"
            if path in active_files:
                findings.fail("rule-25", path, line_no, message)
            else:
                findings.info("rule-25", path, line_no, message + " (inactive scope)")


def check_rule_22(findings, files, active_files):
    pattern = re.compile(r"Players\.PlayerRemoving:Connect")
    for path in files:
        if os.path.basename(path) != "init.lua":
            continue
        if os.path.normpath(path) == os.path.normpath(SYSTEM_MGR):
            continue
        text = read_text(path)
        for match in pattern.finditer(text):
            message = (
                "systems must not hook Players.PlayerRemoving; implement PlayerRemoving "
                "and let SystemMgr orchestrate (FRAMEWORK 8.5 rule 22)"
            )
            if path in active_files:
                findings.fail("rule-22", path, line_of(text, match.start()), message)
            else:
                findings.info("rule-22", path, line_of(text, match.start()), message + " (inactive scope)")


def check_rule_sync(findings, config):
    """Reuses the `check` classification so framework-check and check agree."""
    if config is None:
        findings.info("rule-sync", CONFIG, 1, "no rules sync config; skipped")
        return
    if not os.path.isdir(config["centralRoot"]):
        findings.info("rule-sync", CONFIG, 1, "central root %s not found; skipped" % config["centralRoot"])
        return
    for result in evaluate_sync(config):
        status = result["status"]
        message = "%s%s" % (status, ": %s" % result["detail"] if result["detail"] else "")
        if status in FAIL_STATUSES:
            findings.fail("rule-sync", result["target"], 1, message)
        elif status != "in-sync":
            findings.info("rule-sync", result["target"], 1, message)


def find_tool(tool):
    """Locates a linter/formatter binary: IDE-managed extension storage and
    aftman tool storage first (a PATH shim may refuse to run outside its
    aftman.toml scope), then PATH."""
    candidates = []
    home = os.path.expanduser("~")
    if os.name == "nt":
        appdata = os.environ.get("APPDATA")
        if appdata:
            for ide in ("Cursor", "Code"):
                base = os.path.join(appdata, ide, "User", "globalStorage")
                if tool == "stylua":
                    candidates.append(os.path.join(base, "johnnymorganz.stylua", "stylua.exe"))
                elif tool == "selene":
                    candidates.append(os.path.join(base, "kevingamer3d2.selene-vscode", "selene.exe"))
                    candidates.append(os.path.join(base, "kampfkarren.selene-vscode", "selene.exe"))
        storage_glob = os.path.join(home, ".aftman", "tool-storage", "*", tool, "*", tool + ".exe")
    else:
        base = os.path.join(home, "Library", "Application Support", "Cursor", "User", "globalStorage")
        if tool == "stylua":
            candidates.append(os.path.join(base, "johnnymorganz.stylua", "stylua"))
        elif tool == "selene":
            candidates.append(os.path.join(base, "kevingamer3d2.selene-vscode", "selene"))
            candidates.append(os.path.join(base, "kampfkarren.selene-vscode", "selene"))
        storage_glob = os.path.join(home, ".aftman", "tool-storage", "*", tool, "*", tool)
    candidates.extend(sorted(glob.glob(storage_glob), reverse=True))
    for candidate in candidates:
        if os.path.isfile(candidate):
            return candidate
    return shutil.which(tool)


def cmd_find_tool(args):
    path = find_tool(args.tool)
    if path:
        print(path)
        return
    print("%s not found" % args.tool, file=sys.stderr)
    raise SystemExit(1)


def stylua_check_files(stylua):
    """Advisory stylua comparison: mirrors src to a temp tree with LF line
    endings, then reports which files stylua would reformat. Line-ending
    differences therefore never count."""
    if not os.path.isdir("src"):
        return [], None
    tmp = tempfile.mkdtemp(prefix="stylua-check-")
    try:
        src_root = os.path.join(tmp, "src")
        for root, _dirs, files in os.walk("src"):
            for name in files:
                if not name.endswith((".lua", ".luau")):
                    continue
                source = os.path.join(root, name)
                target = os.path.join(src_root, os.path.relpath(source, "src"))
                os.makedirs(os.path.dirname(target), exist_ok=True)
                with open(target, "w", encoding="utf-8", newline="\n") as handle:
                    handle.write(norm(read_text(source)))
        args = [stylua, "--check", "src"]
        if os.path.isfile("stylua.toml"):
            args = [stylua, "--config-path", os.path.abspath("stylua.toml"), "--check", "src"]
        try:
            result = subprocess.run(
                args, cwd=tmp, capture_output=True, text=True, encoding="utf-8", errors="replace"
            )
        except OSError as error:
            return [], "failed to run stylua: %s" % error
        diffs = []
        for line in (result.stdout + result.stderr).splitlines():
            if line.startswith("Diff in "):
                diffs.append(line[len("Diff in "):].rstrip(":"))
        if result.returncode != 0 and not diffs:
            detail = (result.stderr or result.stdout).strip()
            return diffs, "stylua exited with code %s%s" % (
                result.returncode,
                ": %s" % detail if detail else "",
            )
        return diffs, None
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def is_inactive_system_file(path, registry):
    """True when path lives under Systems/<name> and <name> is not registered."""
    norm_path = os.path.normpath(path)
    prefix = os.path.normpath(SYSTEMS_DIR)
    if not norm_path.startswith(prefix + os.sep):
        return False
    rel = os.path.relpath(norm_path, prefix)
    top = rel.split(os.sep, 1)[0]
    return top not in registry


def check_format(findings, registry):
    stylua = find_tool("stylua")
    selene = find_tool("selene")

    if selene:
        try:
            result = subprocess.run(
                [selene, "--allow-warnings", "--display-style", "Json2", "src"],
                capture_output=True, text=True, encoding="utf-8", errors="replace",
            )
        except OSError as error:
            findings.fail("format", "selene", 1, "failed to run: %s" % error)
        else:
            errors_seen = False
            diagnostics_seen = 0
            output = (result.stdout or "") + "\n" + (result.stderr or "")
            for raw in output.splitlines():
                try:
                    diag = json.loads(raw)
                except ValueError:
                    continue
                if diag.get("severity") != "Error":
                    continue
                diagnostics_seen += 1
                label = diag.get("primary_label") or {}
                filename = label.get("filename") or "?"
                line = (label.get("span") or {}).get("start_line", 1)
                message = diag.get("message") or diag.get("code") or "selene error"
                if filename != "?" and is_inactive_system_file(filename, registry):
                    findings.info(
                        "format", "selene", line,
                        "%s: %s (inactive scope)" % (filename, message),
                    )
                else:
                    errors_seen = True
                    findings.fail("format", "selene", line, "%s: %s" % (filename, message))
            if result.returncode != 0 and diagnostics_seen == 0:
                detail = (result.stderr or result.stdout).strip()
                findings.fail(
                    "format",
                    "selene",
                    1,
                    "selene exited with code %s%s"
                    % (result.returncode, ": %s" % detail if detail else ""),
                )
            elif not errors_seen:
                print("[format] selene clean (errors gate; warnings allowed)")
    else:
        print("[format] selene not found; skipped")

    if stylua:
        diffs, execution_error = stylua_check_files(stylua)
        if execution_error:
            findings.info("format", "stylua", 1, "%s (advisory; not checked)" % execution_error)
        elif diffs:
            findings.info(
                "format", "stylua", 1,
                "stylua would reformat %d files (advisory; style/version skew): %s"
                % (len(diffs), ", ".join(diffs[:10])),
            )
        else:
            print("[format] stylua clean")
    else:
        print("[format] stylua not found; skipped")


def cmd_framework_check(args):
    registry = parse_registry()
    findings = Findings()
    files, active_files = scope_files(registry, args.include_unregistered or args.strict_activation)
    try:
        config = load_sync_config()
    except SystemExit:
        config = None
    if config is not None and args.central_root is not None:
        config["centralRoot"] = args.central_root
    check_registry(findings, registry, args.strict_activation)
    check_dangling_refs(findings, files, registry, active_files)
    check_dangling_requires(findings, files, active_files)
    check_remote_contract(findings, files, registry)
    check_rule_25(findings, files, active_files)
    check_rule_22(findings, files, active_files)
    check_rule_sync(findings, config)
    check_format(findings, registry)
    findings.print_all(args.json)
    sys.exit(1 if findings.failed else 0)


def cmd_check(_args):
    config = load_sync_config()
    if not os.path.isdir(config["centralRoot"]):
        raise SystemExit("central root not found: %s" % config["centralRoot"])
    results = evaluate_sync(config)
    failed = False
    for result in results:
        status = result["status"]
        suffix = " (%s)" % result["detail"] if result["detail"] else ""
        print("[%s] %s%s" % (status, result["target"], suffix))
        if status in FAIL_STATUSES:
            failed = True
    print("baseline: %s" % (config["centralBaseline"] or "<none recorded>"))
    for line in coverage_lines(config):
        print(line)
    if failed:
        sys.exit(1)
    print("Rules are in sync with %s" % config["centralRoot"])


def read_bytes(path):
    with open(path, "rb") as handle:
        return handle.read()


def copy_bytes(source, target):
    with open(source, "rb") as handle_in:
        data = handle_in.read()
    with open(target, "wb") as handle_out:
        handle_out.write(data)


def write_with_local_regions(source, target, regions):
    """Copies source to target and re-appends the target's project-local regions."""
    text = read_text(source)
    if regions:
        text = text.rstrip("\r\n") + "\n\n" + "\n\n".join(regions) + "\n"
    with open(target, "w", encoding="utf-8", newline="") as handle:
        handle.write(text)


def cmd_sync(args):
    config = load_sync_config()
    central_root = config["centralRoot"]
    for entry in config["files"]:
        source = os.path.normpath(os.path.join(central_root, entry["source"]))
        target = os.path.normpath(entry["target"])
        if not os.path.isfile(source):
            raise SystemExit("missing source file: %s" % source)
        target_exists = os.path.isfile(target)
        source_bytes = read_bytes(source)
        regions = []
        if target_exists:
            target_bytes = read_bytes(target)
            target_text, regions = strip_local_regions(read_text(target))
            bytes_differ = target_bytes != source_bytes
            content_differs = not same_text(source_bytes.decode("utf-8", "replace"), target_text)
        else:
            bytes_differ = True
            content_differs = True
        local_note = " (keeping %d project-local region(s))" % len(regions) if regions else ""
        if args.dry_run:
            if not target_exists:
                print("[dry-run] would create %s" % entry["target"])
            elif not content_differs and (not bytes_differ or regions):
                print("[dry-run] %s up to date%s" % (entry["target"], local_note))
            elif not content_differs:
                print("[dry-run] would overwrite %s (identical content, line endings differ)" % entry["target"])
            else:
                print("[dry-run] would overwrite %s (backup: %s.pre-sync.bak)%s"
                      % (entry["target"], target, local_note))
            continue
        target_dir = os.path.dirname(target)
        if target_dir and not os.path.isdir(target_dir):
            os.makedirs(target_dir, exist_ok=True)
        if target_exists and (not bytes_differ or (not content_differs and regions)):
            print("%s up to date%s" % (entry["target"], local_note))
            continue
        if target_exists and bytes_differ:
            copy_bytes(target, target + ".pre-sync.bak")
            print("Backed up %s -> %s.pre-sync.bak" % (entry["target"], target))
        if regions:
            write_with_local_regions(source, target, regions)
        else:
            copy_bytes(source, target)
        print("Synced %s%s" % (entry["target"], local_note))


def cmd_init_central(args):
    config = load_sync_config()
    central_root = config["centralRoot"]
    project_name = os.path.basename(os.path.abspath(os.getcwd()))
    selected = [os.path.normpath(path) for path in (args.only or [])]
    plan = []
    for entry in config["files"]:
        source = os.path.normpath(entry["target"])
        if selected and source not in selected:
            continue
        target = os.path.normpath(os.path.join(central_root, entry["source"]))
        if not os.path.isfile(source):
            raise SystemExit("missing project file: %s" % source)
        text, regions = strip_local_regions(read_text(source))
        if project_name and project_name in text:
            raise SystemExit(
                "refusing to contribute %s: content still names the project directory %r"
                % (entry["target"], project_name)
            )
        if os.path.isfile(target) and not args.force:
            if same_text(text, read_text(target)):
                print("%s already matches CentralRules; skipped" % entry["target"])
                continue
            raise SystemExit(
                "refusing to overwrite existing central file %s (use --force after reviewing the diff)"
                % entry["source"]
            )
        plan.append((entry, source, target, text, regions))
    unknown = [path for path in selected
               if path not in [os.path.normpath(entry["target"]) for entry in config["files"]]]
    if unknown:
        raise SystemExit("--only names unmanaged file(s): %s" % ", ".join(unknown))
    for entry, source, target, text, regions in plan:
        note = " (dropped %d project-local region(s))" % len(regions) if regions else ""
        if args.dry_run:
            print("[dry-run] would write %s%s" % (entry["source"], note))
            continue
        target_dir = os.path.dirname(target)
        if target_dir and not os.path.isdir(target_dir):
            os.makedirs(target_dir, exist_ok=True)
        if regions:
            with open(target, "w", encoding="utf-8", newline="") as handle:
                handle.write(text.rstrip("\r\n") + "\n")
        else:
            copy_bytes(source, target)
        print("Initialized %s%s" % (entry["source"], note))


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="command")

    check_parser = sub.add_parser("framework-check", help="run framework static checks")
    check_parser.add_argument("--include-unregistered", action="store_true",
                              help="also scan unregistered system directories")
    check_parser.add_argument("--strict-activation", action="store_true",
                              help="unregistered directories become failures")
    check_parser.add_argument("--json", action="store_true", help="print findings as JSON")
    check_parser.add_argument("--central-root", default=None,
                              help="override centralRoot from .rules-sync.json")
    check_parser.set_defaults(func=cmd_framework_check)

    find_tool_parser = sub.add_parser(
        "find_tool",
        help="locate a supported formatter or linter executable",
        description="Search IDE-managed extension storage, Aftman tool storage, then PATH.",
    )
    find_tool_parser.add_argument("tool", choices=("stylua", "selene"), help="tool to locate")
    find_tool_parser.set_defaults(func=cmd_find_tool)

    sub.add_parser("check", help="classify managed rule files against the adopted baseline").set_defaults(
        func=cmd_check)

    sync_parser = sub.add_parser("sync", help="copy central rule files into the project")
    sync_parser.add_argument("--dry-run", action="store_true", help="print planned overwrites without writing")
    sync_parser.set_defaults(func=cmd_sync)

    init_parser = sub.add_parser("init-central", help="contribute project rule files to the central repository")
    init_parser.add_argument("--only", action="append", metavar="TARGET",
                             help="contribute only this managed project file (repeatable)")
    init_parser.add_argument("--force", action="store_true",
                             help="overwrite existing central files")
    init_parser.add_argument("--dry-run", action="store_true", help="print the plan without writing")
    init_parser.set_defaults(func=cmd_init_central)

    args = parser.parse_args()
    if args.command is None:
        parser.print_help()
        sys.exit(2)
    args.func(args)


if __name__ == "__main__":
    main()
