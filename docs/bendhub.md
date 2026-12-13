# BWF · Bend Web Framework

Import individual modules directly from this package with Bend 2.0.41.
Use the package name and version or its content hash as the prefix.
For example, replace PACKAGE with the address shown on BendHub.

```bend
import Base
import PACKAGE/Html.bend as Html

def main() -> String:
  Html.escape("<BWF>")
```

The package contains the Bend modules and their C and JavaScript effects.
For filesystem routes, inline HTML, TypedSQL, OpenAPI and browser assets,
use the [BWF CLI and guide](https://github.com/vcombey/bwf).
