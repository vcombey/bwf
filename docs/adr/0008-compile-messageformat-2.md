# Compile MessageFormat 2 catalogs to Bend

BWF uses Unicode MessageFormat 2 strings so translations can move between
frameworks and tools. The reference locale defines the inputs for generated
Bend functions, and the build checks every locale against that contract.
An existing MF2 parser and pinned Unicode CLDR data supply syntax and
locale rules. Generating pure Bend gives Bun and native builds the same
rendering implementation and moves catalog errors to compile time.
