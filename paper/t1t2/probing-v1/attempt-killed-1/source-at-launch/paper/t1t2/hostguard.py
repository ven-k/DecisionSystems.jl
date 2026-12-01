"""Host-sharing guard for the batch launchers (demeter2 rules set by the author, 2026-11-25).

- At most CORE_CAP (48) of our jobs at once.
- Yield to everyone else: before starting a job, measure the CPU used by every
  process outside our job sessions (other users and the author's own other work)
  and keep ours to NCPU - others - RESERVE. Running jobs are not paused; they
  run at `nice -n 19`, so the kernel gives others priority meanwhile.
- Stop immediately if MemAvailable falls to MIN_AVAIL_GB (50 GB): SIGKILL every
  job's process group, launch nothing more, write STOPPED.txt.

Every decision is logged to <out>/guard.log.
"""
import math, os, signal, subprocess, threading, time

CORE_CAP = int(os.environ.get('CORE_CAP', '48'))
MIN_AVAIL_GB = float(os.environ.get('MIN_AVAIL_GB', '50'))
RESERVE = 2
NCPU = os.cpu_count()
TCK = os.sysconf('SC_CLK_TCK')


def mem_available_gb():
    with open('/proc/meminfo') as f:
        for line in f:
            if line.startswith('MemAvailable:'):
                return int(line.split()[1]) / 2**20


def _ticks():
    out = {}
    for d in os.listdir('/proc'):
        if not d.isdigit(): continue
        try:
            with open(f'/proc/{d}/stat') as f: st = f.read()
        except OSError:
            continue
        x = st.rsplit(')', 1)[1].split()           # x[0] is field 3 (state)
        out[int(d)] = (int(x[3]), int(x[11]) + int(x[12]))   # session id, utime+stime
    return out


class Guard:
    def __init__(self, out):
        self.out = out; out.mkdir(parents=True, exist_ok=True)
        self.log = open(out / 'guard.log', 'a', buffering=1)
        self.sessions = set(); self.lock = threading.Lock()
        self.stopped = threading.Event(); self.done = threading.Event()
        self.note(f'start cap={CORE_CAP} ncpu={NCPU} reserve={RESERVE} min_avail_gb={MIN_AVAIL_GB} '
                  f'avail_gb={mem_available_gb():.1f}')
        threading.Thread(target=self._watch_memory, daemon=True).start()

    def note(self, msg):
        self.log.write(time.strftime('%Y-%m-%d %H:%M:%S ') + msg + '\n')

    def others_cores(self, interval=3.0):
        a = _ticks(); time.sleep(interval); b = _ticks()
        with self.lock: ours = set(self.sessions) | {os.getsid(0)}
        used = sum(t - a.get(p, (s, 0))[1] for p, (s, t) in b.items() if s not in ours)
        return max(0.0, used / TCK / interval)

    def slots(self):
        o = self.others_cores()
        return max(0, min(CORE_CAP, NCPU - math.ceil(o) - RESERVE)), o

    def _watch_memory(self):
        last = 0.0
        while not self.done.is_set():
            m = mem_available_gb()
            if m <= MIN_AVAIL_GB:
                self.stop(f'MemAvailable {m:.1f} GB <= {MIN_AVAIL_GB} GB')
                return
            if time.time() - last > 60: self.note(f'mem avail_gb={m:.1f}'); last = time.time()
            time.sleep(1.0)

    def stop(self, why):
        self.stopped.set()
        with self.lock: sids = list(self.sessions)
        for sid in sids:
            try: os.killpg(sid, signal.SIGKILL)
            except ProcessLookupError: pass
        self.note(f'STOP: {why}; killed {len(sids)} job groups')
        (self.out / 'STOPPED.txt').write_text(time.strftime('%Y-%m-%d %H:%M:%S ') + why + '\n')

    def run(self, jobs, start, finish):
        """jobs: list of specs, started in order. start(spec) -> (Popen, ctx); finish(spec, ctx, rc) -> record."""
        queue, running, results, last_check, allowed = list(jobs), {}, [], 0.0, 0
        while (queue or running) and not self.stopped.is_set():
            for p in [p for p in running if p.poll() is not None]:
                spec, ctx = running.pop(p)
                with self.lock: self.sessions.discard(p.pid)
                results.append(finish(spec, ctx, p.returncode))
            if queue and time.time() - last_check > 15:
                allowed, o = self.slots(); last_check = time.time()
                self.note(f'others={o:.1f} cores allowed={allowed} running={len(running)} queued={len(queue)}')
            while queue and len(running) < allowed and not self.stopped.is_set():
                spec = queue.pop(0); p, ctx = start(spec)
                with self.lock: self.sessions.add(p.pid)
                running[p] = (spec, ctx)
            time.sleep(2.0)
        for p, (spec, ctx) in running.items():       # only reached after a stop
            p.wait(); results.append(finish(spec, ctx, p.returncode))
        self.done.set()
        self.note('stopped' if self.stopped.is_set() else 'all jobs finished')
        return results, not self.stopped.is_set()


def popen(cmd, env, cwd, log):
    """Start a job in its own session (so the guard can kill its whole group) at nice 19."""
    fh = open(log, 'w')
    p = subprocess.Popen(['nice', '-n', '19', *cmd], env=env, cwd=cwd, stdout=fh, stderr=subprocess.STDOUT,
                         start_new_session=True)
    return p, fh
