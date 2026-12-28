## MODIFIED Requirements

### Requirement: The strict build lists every warning

`make test-strict-build` SHALL compile Sources and the tests with warnings as errors, and SHALL fail when there is a warning, also one of the package manager, of `Package.swift` or of the linker. A strict build stops at the first module that has one, so on failure `scripts/strict-build.sh` SHALL build the package again from nothing without the flag, and print the output of the strict build, then the warnings of the second build, and their number. When the second build fails as well, its whole output SHALL be printed first, and the script SHALL say that warnings can be missing from the list.

A warning is a line that says so first, after the place in the code or the name of the program it comes from. An error or a note that quotes one is none, and neither is a line of quoted source, which ends the warning it stands behind. A warning is listed with the lines that belong to it: those that are indented, such as the file names of the package manager, and the one that says where a macro is used when the warning is in the macro. The same warning with the same lines is listed once, and the number counts each warning once, however many lines it has. Output that cannot be read SHALL end the run as a failure of its own (status 2), not count as no warnings.

One strict build runs at a time in a checkout, because they share folders. A second one SHALL say that it waits, and wait until the first ends, however it ends, also when the script is replaced or `.build` is deleted in between.

#### Scenario: A warning in a macro

- **WHEN** the same warning is in a macro that is used at two places
- **THEN** it is listed with each of the two places, and counted twice

##### Example: two classes with the same deprecated type

- **GIVEN** two `@Observable` classes in one file, on lines 5 and 6, each with a variable of a deprecated type
- **WHEN** the strict build fails and the package is built again
- **THEN** the list names lines 5 and 6 as the places where the macro is used, and the number is that of the warnings and not of the lines

#### Scenario: Two strict builds at once

- **WHEN** a second strict build is started in a checkout while the first builds
- **THEN** it says that it waits for another run, and both end with the warnings of the code

##### Example: the script is replaced, or .build is deleted

- **GIVEN** a first run that has started to build
- **WHEN** `scripts/strict-build.sh` is replaced by a new file, or `.build` is deleted, and a second run is started
- **THEN** the second one waits until the first has ended
