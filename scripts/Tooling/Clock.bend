import Base

# The monotonic clock is shared across the benchmark client and the watcher.
def microseconds() -> IO(Nat):
  import "./clock.c"
