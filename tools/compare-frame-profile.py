#!/usr/bin/env python3
"""Paired wall-clock timing for two Summit Line worktrees (Godot 4.8).
Run on Linux with a real display. No third-party Python packages.
Example: python3 tools/compare-frame-profile.py ../summit-before . --output results
The same external probe runs both trees; both must contain the game under ski_game/.
This test does not edit any tracked game files. Godot may create its normal import cache.
"""
import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import re
import statistics as stats
import subprocess
import sys
import tempfile


def arguments():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("baseline", type=Path)
    p.add_argument("candidate", type=Path)
    p.add_argument("--output", type=Path, required=True,
                   help="new directory for raw starts/ends/timings, logs, summary and final PNGs")
    p.add_argument("--resolution", default="1920x1080")
    p.add_argument("--pairs", type=int, default=4, help="paired runs per mode; alternate AB/BA")
    p.add_argument("--warmup", type=int, default=120, help="unmeasured drawn frames")
    p.add_argument("--frames", type=int, default=360, help="measured intervals per run")
    p.add_argument("--sim-hz", type=int, default=60, help="autoplay simulation FPS, not measured FPS")
    p.add_argument("--godot", default=os.environ.get("GODOT_BIN", "godot"))
    p.add_argument("--gpu-index", type=int, help="Godot Forward+ device index, useful on a hybrid laptop")
    p.add_argument("--expect-adapter", help="reject a run whose actual Vulkan adapter name lacks this text")
    p.add_argument("--modes", nargs="+", choices=("park", "race"), default=["park", "race"])
    p.add_argument("--no-capture", action="store_true", help="skip the post-measurement final frame PNG")
    p.add_argument("--allow-preset-difference", action="append", default=[],
                   choices=("msaa", "screen_aa", "ssao", "glow", "mist", "sun_angle", "sun_shadow_mode",
                            "sun_shadow_m", "sun_split_1"),
                   help="allow just this effective control to differ across SOURCE revisions; no override is applied")
    for side in ("baseline", "candidate"):
        p.add_argument(f"--{side}-quality", type=int, choices=range(3), default=2,
                       help="real F3 preset: 0 Low / 1 Medium / 2 High (default)")
        p.add_argument(f"--{side}-treatment", choices=("stock", "fxaa", "atlas-2048", "fixed-penumbra", "combined",
                                                                 "range-240", "two-cascades", "near-shadows", "no-ssao",
                                                                 "low-ssao", "no-glow", "no-mist", "near-no-ssao"),
                       default="stock", help="optional benchmark-only override; combined applies all three")
    args = p.parse_args()
    if (min(args.pairs, args.warmup, args.frames, args.sim_hz) < 1
            or (args.gpu_index is not None and args.gpu_index < 0)
            or re.fullmatch(r"[1-9]\d*x[1-9]\d*", args.resolution) is None):
        p.error("Use positive pair/frame counts and WIDTHxHEIGHT.")
    return args


def run(cmd, log, env):
    with log.open("w", encoding="utf8") as f:
        result = subprocess.run(cmd, env=env, stdout=f, stderr=subprocess.STDOUT)
    if result.returncode:
        raise SystemExit(f"Command failed ({result.returncode}): see {log}")
    return log.read_text(encoding="utf8", errors="replace")


def percentile(values, quantile):
    ordered = sorted(values)
    return ordered[math.ceil(quantile * len(ordered)) - 1]


def metrics(result):
    ms = [us / 1000 for us in result["frame_us"]]
    return {"fps": 1000 / stats.mean(ms), "median_ms": stats.median(ms),
            "p95_ms": percentile(ms, 0.95), "p99_ms": percentile(ms, 0.99),
            "draw_calls_median": stats.median(result["draw_calls"]),
            "primitives_median": stats.median(result["primitives"])}


def main():
    args = arguments()
    if not sys.platform.startswith("linux"):
        raise SystemExit("This benchmark isolates Godot player data using Linux XDG paths. Run on Linux.")
    trees = {"baseline": args.baseline.resolve(), "candidate": args.candidate.resolve()}
    settings = {side: {"quality": getattr(args, f"{side}_quality"), "treatment": getattr(args, f"{side}_treatment")}
                for side in trees}
    probe = Path(__file__).resolve().with_name("frame_profile.gd")
    for name, tree in trees.items():
        if not (tree / "ski_game/project.godot").is_file():
            raise SystemExit(f"No ski_game/project.godot under {tree}")
        dirty = subprocess.check_output(["git", "-C", str(tree), "status", "--porcelain",
                                         "--untracked-files=all", "--", "ski_game"], text=True)
        if dirty.strip():
            raise SystemExit(f"{name} has uncommitted game files; use a clean checkout for revision-tagged results.")
    out = args.output.resolve()
    out.mkdir(parents=True, exist_ok=False)
    revisions = {name: subprocess.check_output(["git", "-C", str(tree), "rev-parse", "HEAD"],
                                                text=True).strip() for name, tree in trees.items()}
    summary = {"commits": revisions, "resolution": args.resolution, "sim_hz": args.sim_hz,
               "settings": settings, "allowed_source_differences": args.allow_preset_difference, "warmup": args.warmup, "frames": args.frames, "pairs": args.pairs, "modes": {}}
    # Avoid a player's real settings, records or ghosts contaminating either half. On Linux
    # XDG_DATA_HOME is the standard Godot user-data location. Keep the functioning display
    # socket and driver/shader caches; the benchmark must use the same device/adapter.
    with tempfile.TemporaryDirectory(prefix="summit-profile-") as temp:
        env = os.environ.copy()
        env["XDG_DATA_HOME"] = str(Path(temp) / "data")
        env["XDG_CONFIG_HOME"] = str(Path(temp) / "config")
        for tree, path in trees.items():
            run([args.godot, "--headless", "--path", str(path / "ski_game"), "--import"],
                out / f"{tree}-import.log", env)
        for mode in args.modes:
            # Park approaches the first kicker, Race carves on a seeded course.
            route = (["--startz=72", "--vtarget=15", "--trick=grab=r"] if mode == "park" else
                     ["--startz=190", "--vtarget=18"])
            ratios = []
            pictures = {"baseline": [], "candidate": []}
            runs = []
            for pair in range(args.pairs):
                records = {}
                for name in (("baseline", "candidate") if pair % 2 == 0 else ("candidate", "baseline")):
                    stem = f"{mode}-{pair + 1}-{name}"
                    cmd = [args.godot, "--path", str(trees[name] / "ski_game"), "--windowed",
                           "--resolution", args.resolution, "--disable-vsync", "--max-fps", "0",
                           "--fixed-fps", str(args.sim_hz), "--audio-driver", "Dummy",
                           "--rendering-method", "forward_plus", "--rendering-driver", "vulkan",
                           *(["--gpu-index", str(args.gpu_index)] if args.gpu_index is not None else []),
                           "--script", str(probe), "--", "--autoplay", f"--{mode}", f"--quality={settings[name]['quality']}",
                           f"--profile-treatment={settings[name]['treatment']}",
                           "--assist=0", f"--warmup={args.warmup}", f"--samples={args.frames}", *route]
                    if args.expect_adapter:
                        cmd.append(f"--expect-adapter={args.expect_adapter}")
                    if not args.no_capture:
                        cmd.append(f"--snapshot={out / (stem + '.png')}")
                    print(f"Running {stem} …", flush=True)
                    log = run(cmd, out / f"{stem}.log", env)
                    lines = [l.split("SUMMIT_PROFILE ", 1)[1] for l in log.splitlines()
                             if "SUMMIT_PROFILE " in l]
                    if len(lines) != 1:
                        raise SystemExit(f"Missing or ambiguous profile output in {stem}.log")
                    result = json.loads(lines[0])
                    if args.expect_adapter and args.expect_adapter.casefold() not in result["gpu"].casefold():
                        raise SystemExit(f"Expected adapter containing {args.expect_adapter!r}; got {result['gpu']!r}")
                    if (len(result["frame_us"]) != args.frames or min(result["frame_us"]) <= 0
                            or min(result["primitives"]) <= 0 or max(result["draw_calls"]) <= 0
                            or result["end"]["tick"] <= result["start"]["tick"]):
                        raise SystemExit(f"Insufficient drawn gameplay frames in {stem}")
                    if (result["size"] != "(" + args.resolution.replace("x", ", ") + ")"
                            or result["quality"] != settings[name]["quality"] or result["renderer"] != "forward_plus"
                            or result["treatment"] != settings[name]["treatment"]
                            or result["vsync_mode"] != 0):
                        raise SystemExit(f"Unexpected resolution/renderer/preset/cap in {stem}")
                    if (result["treatment"] in ("fxaa", "combined")
                            and (result["msaa"] != 0 or result["screen_aa"] != 1)):
                        raise SystemExit(f"FXAA override did not apply in {stem}")
                    if result["treatment"] in ("fixed-penumbra", "combined") and result["sun_angle"] != 0:
                        raise SystemExit(f"Sun shadow override did not apply in {stem}")
                    if not args.no_capture:
                        png = out / (stem + ".png")
                        pictures[name].append(hashlib.sha256(png.read_bytes()).hexdigest())
                    records[name] = result
                    (out / f"{stem}.json").write_text(json.dumps(result) + "\n")
                    print(f"  {metrics(result)}", flush=True)
                a, b = records["baseline"], records["candidate"]
                same = ("start", "end", "gpu", "godot", "renderer", "size", "vsync_mode")
                applied = ("quality", "treatment", "msaa", "screen_aa", "ssao", "glow", "mist",
                           "sun_angle", "sun_shadow_mode", "sun_shadow_m", "sun_split_1")
                # A settings experiment must not silently change unrelated controls.
                # The atlas is a write-only RenderingServer setting; the requested override
                # is saved in "treatment", not misrepresented as a hardware readback.
                if settings["baseline"] == settings["candidate"]:
                    same += tuple(k for k in applied if k not in args.allow_preset_difference)
                elif settings["baseline"]["quality"] == settings["candidate"]["quality"]:
                    allowed = {"treatment"}
                    for config in settings.values():
                        treatment = config["treatment"]
                        if treatment in ("combined", "fxaa"):
                            allowed.update(("msaa", "screen_aa"))
                        if treatment in ("combined", "fixed-penumbra"):
                            allowed.add("sun_angle")
                        if treatment in ("near-shadows", "near-no-ssao", "range-240"):
                            allowed.add("sun_shadow_m")
                        if treatment in ("near-shadows", "near-no-ssao", "two-cascades"):
                            allowed.update(("sun_shadow_mode", "sun_split_1"))
                        if treatment in ("no-ssao", "near-no-ssao"):
                            allowed.add("ssao")
                        if treatment == "no-glow":
                            allowed.add("glow")
                        if treatment == "no-mist":
                            allowed.add("mist")
                    same += tuple(k for k in applied if k not in allowed and k not in args.allow_preset_difference)
                if any(a[k] != b[k] for k in same):
                    fields = ", ".join(k for k in same if a[k] != b[k])
                    raise SystemExit(f"Unmatched workload/settings ({fields}) in {mode} pair {pair + 1}")
                ma, mb = metrics(a), metrics(b)
                ratios.append(mb["fps"] / ma["fps"])
                runs.append({"pair": pair + 1, "baseline": ma, "candidate": mb, "fps_ratio": ratios[-1]})
            summary["modes"][mode] = {"gpu": a["gpu"], "renderer": a["renderer"], "godot": a["godot"],
                                      "runs": runs, "median_fps_ratio": stats.median(ratios),
                                      "range_fps_ratio": [min(ratios), max(ratios)],
                                      "effective": {"baseline": {k: a[k] for k in applied},
                                                    "candidate": {k: b[k] for k in applied}}}
            for metric in ("median_ms", "p95_ms"):
                gains = [100 * (1 - r["candidate"][metric] / r["baseline"][metric]) for r in runs]
                summary["modes"][mode][f"{metric}_reduction_percent"] = {
                    "median": stats.median(gains), "per_pair": gains}
            if not args.no_capture:
                summary["modes"][mode]["capture_sha256"] = pictures
                summary["modes"][mode]["pairs_with_identical_pngs"] = sum(
                    a == b for a, b in zip(pictures["baseline"], pictures["candidate"]))
                summary["modes"][mode]["baseline_repeat_consistent"] = (
                    len(set(pictures["baseline"])) == 1 if args.pairs > 1 else None)
            print(f"{mode}: median paired FPS ratio {stats.median(ratios):.3f}x "
                  f"[{min(ratios):.3f}, {max(ratios):.3f}]")
            (out / "summary.json").write_text(json.dumps(summary, indent=2) + "\n")


if __name__ == "__main__":
    main()
