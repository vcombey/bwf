// Bend's event loop resumes effects when their descriptor is ready or their
// deadline expires. The owner follows each IO activation across those waits.
let bwf_binding, bwf_last_owner = 0;

function bwf_effect(name) {
  return (...args) => {
    const k = args.pop();
    bwf_binding ??= require(BWF_EFFECTS_MODULE);
    const opensRefresh = name === "exchange" && (args[1] === 0 || args[1] === 3);
    const opensRequest = name === "server_log" && args[0] === 1 && !io_active.owner;
    if (opensRefresh || opensRequest) {
      io_active.owner = ++bwf_last_owner;
    }
    function finish(value) {
      if (value?.resume === undefined) return value;
      const at = value.delay === undefined ? Infinity : performance.now() + value.delay;
      io_park_on(value.fd, value.out ?? false, k, () => finish(value.resume()), at);
    }
    return finish(bwf_binding[name](io_active.owner ?? 0, ...args));
  };
}
