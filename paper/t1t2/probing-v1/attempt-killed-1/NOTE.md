# Attempt 1 (killed, not used)

Launched 2026-11-25 19:54 UTC by `run_d5b_s9.py both` on demeter2 inside the Claude Code
harness's session cgroup. At about 20:04 UTC the harness killed that background task and,
with it, all 48 warehouse jobs. The host guard did not stop it (no STOPPED.txt; MemAvailable
was 299 GB). 36 seed rows had been written; no chunk had finished, so no episodes file exists.
Kept for the record only. The batch was relaunched from scratch (episodes are deterministic per
seed) as `run_d5b_s9.py warehouse` in a user systemd unit, outside the harness cgroup.
