"""`sbtest build`: incremental engine build of the tree under test (cmake preset linux-release)."""
import os
import subprocess

from . import util


def run(ctx, args, out):
    jobs = min(6, int(args.jobs or 6))  # never exceed -j 6 (shared desktop machine)
    env_sh = os.path.join(ctx.workspace, "env.sh")
    src = os.path.join(ctx.repo, "source")
    if not os.path.isdir(src):
        out("build: no source/ in %s" % ctx.repo)
        return 2
    target = " --target %s" % " ".join(args.target) if args.target else ""
    configure = ""
    if args.configure or not os.path.exists(os.path.join(ctx.repo, "build", "linux-release", "build.ninja")):
        configure = "cmake --preset=%s && " % args.preset
    cmd = "%scd %s && %scmake --build --preset=%s -j %d%s" % (
        (". %s && " % env_sh) if os.path.exists(env_sh) else "", src, configure, args.preset, jobs, target)
    os.makedirs(ctx.out_root, exist_ok=True)
    tag = util.safe_name(os.path.basename(ctx.repo))
    log = os.path.join(ctx.out_root, "build-%s.log" % tag)
    done = os.path.join(ctx.out_root, "build-%s.done" % tag)
    if args.detach:
        if os.path.exists(done):
            os.unlink(done)
        full = "(%s) > %s 2>&1; echo $? > %s" % (cmd, log, done)
        subprocess.Popen(["setsid", "nohup", "sh", "-c", full], stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL, start_new_session=True)
        out("build started in background: %s\nlog: %s\nexit code will be written to: %s" % (cmd, log, done))
        out("wait with: until [ -f %s ]; do sleep 5; done; cat %s" % (done, done))
        return 0
    out("build: %s" % cmd)
    with open(log, "wb") as f:
        r = subprocess.run(["sh", "-c", cmd], stdout=f, stderr=subprocess.STDOUT)
    with open(done, "w") as f:
        f.write("%d\n" % r.returncode)
    if r.returncode != 0:
        lines = util.tail_file(log, 400)
        errs = [l for l in lines if " error" in l or "error:" in l or "undefined reference" in l][:30]
        out("\n".join(errs or lines[-40:]))
        out(util.red("build FAILED (exit %d); full log: %s" % (r.returncode, log)))
        return 1
    out(util.green("build OK") + " (log %s)" % log)
    return 0
