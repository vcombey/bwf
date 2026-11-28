// Bend's event loop owns the continuation. Resume it when the native worker
// closes its pipe, or when the PostgreSQL pool asks to retry a reservation.
function bwf_effect(name) {
  let binding;
  return (...args) => {
    const k = args.pop();
    binding ??= require(BWF_EFFECTS_MODULE);
    function finish(value) {
      if (value?.resume === undefined) return value;
      const at = value.delay === undefined ? Infinity : performance.now() + value.delay;
      io_park_on(value.fd, false, k, () => finish(value.resume()), at);
    }
    return finish(binding[name](...args));
  };
}
