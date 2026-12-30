"""Exercise the local Hermes registry in a CUP-only profile, without a chat."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
PROFILE = ROOT / ".local/build/hermes-home"
SOURCE = ROOT / "plugins/cup-preview"


def bootstrap():
    profile = PROFILE.resolve()
    if profile != PROFILE:
        raise SystemExit("Choose a clean, non-symlinked CUP workspace")
    profile.mkdir(exist_ok=True, parents=True, mode=0o700)
    link = profile / "plugins/cup-preview"
    link.parent.mkdir(exist_ok=True)
    if link.parent.is_symlink():
        raise SystemExit("Unexpected plugin directory")
    if not link.is_symlink():
        link.symlink_to(SOURCE, target_is_directory=True)
    if link.resolve() != SOURCE:
        raise SystemExit("Another CUP plugin is already linked in the test profile")
    config = profile / "config.yaml"
    expected = "plugins:\n  enabled:\n    - cup-preview\n"
    if not config.exists():
        with config.open("x") as f:
            f.write(expected)
    if config.is_symlink() or config.read_text() != expected:
        raise SystemExit("Use an isolated test profile")
    env = {k: os.environ[k] for k in ("HOME", "PATH", "LANG", "TMPDIR", "CUP_CHROMIUM",
                                      "PLAYWRIGHT_BROWSERS_PATH", "HERMES_REPO") if k in os.environ}
    env["HERMES_HOME"] = str(profile)
    descriptors = ()
    python = os.environ.get("HERMES_PYTHON")
    if not python:
        launcher = shutil.which("hermes") or Path.home() / ".local/bin/hermes"
        python = json.loads(subprocess.check_output(
            [launcher, "--print-runtime-command"], cwd=profile, env=env, text=True))[0]
    if sys.argv[1:] in (["--prepare-study"], ["--check-study"]):
        descriptors = (int(os.environ["CUP_PREPARE_FD"]),)
        env.update(CUP_PREPARE_FD=str(descriptors[0]), CUP_LAB="hermes-isolated",
                   CUP_STUDY_SCOPE="check" if sys.argv[1] == "--check-study" else "prepare")
    subprocess.run([python, "-IB", str(Path(__file__).resolve()), "--isolated"],
                   cwd=profile, env=env, check=True, timeout=180, pass_fds=descriptors)


def verify():
    if Path(os.environ["HERMES_HOME"]) != PROFILE or Path.cwd() != PROFILE:
        raise SystemExit("Expected CUP test profile")
    checkout = Path(os.environ.get("HERMES_REPO", Path.home() / ".hermes/hermes-agent"))
    sys.path.insert(0, str(checkout))
    import hermes_bootstrap  # noqa: F401
    from hermes_cli.plugins import PluginManager
    from tools.registry import registry

    manager = PluginManager()
    manager.discover_and_load()
    assert manager.home_path.resolve() == PROFILE
    entry = registry.get_entry("cup_preview", scope=manager.scope_key)
    assert entry and Path(entry.handler.__code__.co_filename).resolve() == SOURCE / "__init__.py"

    def call(args, name="cup_preview"):
        response = registry.dispatch(name, args, scope=manager.scope_key)
        return json.loads(response) if isinstance(response, str) else response

    checking = os.environ.get("CUP_STUDY_SCOPE") == "check"
    tool = "leapashore_readiness" if checking else "cup_prepare_study"
    other = "cup_prepare_study" if checking else "leapashore_readiness"
    assert registry.get_entry(other, scope=manager.scope_key) is None
    study = registry.get_entry(tool, scope=manager.scope_key)
    if os.environ.get("CUP_LAB") == "hermes-isolated":
        assert study and Path(study.handler.__code__.co_filename).resolve() == SOURCE / "__init__.py"
        for invalid in ({"approve": True}, {"submit": True}, {"application": "another"}):
            assert call(invalid, tool) == {"error": "unsupported-request"}
        receipt = call({}, tool)
        assert receipt in ({"state": "ready" if checking else "awaiting"}, {"state": "blocked"})
        assert call({}, tool) == {"error": "study-unavailable"}
        print(json.dumps({"tool": tool, "denied": 3, "oneShot": True, "receipt": receipt,
                          "commit": subprocess.check_output(
                              ["git", "-C", str(checkout), "rev-parse", "HEAD"], text=True).strip()}))
        return
    assert study is None
    results = []
    for city, district in [("杭州", "西湖区"), ("上海", "浦东新区")]:
        result = call({"city": city, "district": district})
        assert result == {"state": "preview", "source": "local-synthetic-form", "city": city,
                          "district": district, "checked": 12, "submitAttempts": 0}, result
        results.append(result)
    invalid = ({"city": "上海", "district": "浦东新区", "submit": True},
               {"city": "未知", "district": "西湖区"}, {"city": ["上海"], "district": "浦东新区"},
               {"city": "杭州"}, {"city": "杭州", "district": "浦东新区"}, {})
    for bad in invalid:
        assert call(bad) == {"error": "unsupported-request"}
    print(json.dumps({"tool": "cup_preview", "verified": results, "denied": len(invalid),
                      "commit": subprocess.check_output(
                          ["git", "-C", str(checkout), "rev-parse", "HEAD"], text=True).strip()},
                     ensure_ascii=False))


if __name__ == "__main__":
    verify() if sys.argv[1:] == ["--isolated"] else bootstrap()
