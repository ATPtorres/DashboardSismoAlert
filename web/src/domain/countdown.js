export function startDeadlineCountdown({
  seconds,
  now = () => performance.now(),
  schedule = (callback, delay) => setTimeout(callback, delay),
  cancelSchedule = id => clearTimeout(id),
  onTick = () => {},
  onExpire = () => {},
}) {
  if (!Number.isFinite(seconds) || seconds <= 0) throw new RangeError('seconds must be positive');
  const deadline = now() + seconds * 1000;
  let timer = null;
  let stopped = false;

  const update = () => {
    if (stopped) return;
    const remaining = deadline - now();
    if (remaining <= 0) {
      stopped = true;
      onTick(0);
      onExpire();
      return;
    }
    onTick(Math.ceil(remaining / 1000));
    timer = schedule(update, Math.min(1000, remaining));
  };

  onTick(seconds);
  timer = schedule(update, Math.min(1000, seconds * 1000));
  return {
    cancel() {
      if (stopped) return;
      stopped = true;
      if (timer !== null) cancelSchedule(timer);
    },
  };
}
