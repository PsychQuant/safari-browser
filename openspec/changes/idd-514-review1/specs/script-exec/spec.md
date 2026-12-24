## MODIFIED Requirements

### Requirement: Variable capture and substitution

When a step declares `"var": "<name>"`, the command SHALL store the step's result string under that name in a per-invocation variable store. In subsequent steps, a reference `$name` inside any string element of `args` — a `$` followed by a letter or `_` and then letters, digits or `_` — SHALL be looked up in the store and substituted before dispatch. In the code of a step the value is inserted as a string of JavaScript, as the next paragraphs say; in every other argument the text itself is inserted. A `$` followed by anything else (`$1`, `$%`) is not a reference and passes through unchanged. Unresolved references SHALL produce error code `undefinedVariable`. The literal string `\$` SHALL pass through as `$` without lookup. Variable scope SHALL be limited to one `exec` invocation.

Two things are code, a closed list: each argument of a `js` step that is neither an option nor the value of an option (the value of `--url`, `--file` or `--output`, for example, is not code), and the value of `--js` of a `wait` step, also written `--js=…`. The command is read as it is dispatched, by the words of `cmd`: `js --large` and `js` with a space after it are `js`. A page decides what its title and its address say, so in code a captured value SHALL never become code by itself: `$name` SHALL be replaced by the value as a JSON string literal, quotes included. A captured number is a string there as well (`Number($n) + 1`).

A `$name` in code SHALL stand where a value can stand, and a condition of `wait --js` that has a `$name` SHALL be an expression, because `wait` asks whether its value is true: one that is a statement, such as `return document.title !== $t`, one with a `;` behind it, two lines that are not one expression, or one whose parentheses are not in pairs, such as `$t); (1`, which closes the ones that `wait` puts around it (#514), SHALL fail in the same way (#500). A condition without a `$name` is not checked for that, one that has only `${raw:name}` neither: the captured text is put in and it is sent. When it is inside a string, a template, a regular expression or a comment, or when the code does not parse with the value in its place (a missing `+`, as in `'a' $x`), the step SHALL fail with error code `referenceIsNotAValue` and SHALL NOT be dispatched, on both paths; the message SHALL say how to write it, that a condition is an expression whose parentheses are in pairs, and SHALL NOT contain the captured text. In a template, `${$name}` is a place for a value.

`${raw:name}` in code SHALL insert the captured text as it is, for a script that builds code on purpose. Text that comes from a page then runs as code. An unbound name is `undefinedVariable`, as for `$name`. In any other argument `${raw:name}` is plain text.

A step runs as a command, and its parser reads an argument that begins with `-` as an option. So the words of a page SHALL NOT become an option (#492): when an argument that does not begin with `-` as it is written begins with `-` once its values are in it, the step SHALL fail with error code `valueReadAsOption` and SHALL NOT be dispatched. The message SHALL name the argument as it is written, SHALL say what to write instead, for a value (`--` in front) and for the value of an option (`--url=$v`), and SHALL NOT contain the captured text. Three things are not such a case, a closed list: `-` alone, which is a value for the parser; an argument after `--`, where everything is text; and code in which the value is a string literal, which begins with a quote. The exec-level target flags of a step with `--` SHALL be put in front of it. A `--` counts wherever it is written, in `args` or in `cmd` (`fill --`), and only for what follows it.

#### Scenario: capture and reuse

- **WHEN** step 0 is `{"cmd": "get url", "var": "currentUrl"}` and returns `"https://plaud.ai/dashboard"`
- **AND** step 1 is `{"cmd": "js", "args": ["document.title"], "var": "title"}`
- **AND** step 2 is `{"cmd": "js", "args": ["'Page at ' + $currentUrl + ' has title ' + $title"]}`
- **THEN** step 2 SHALL receive the code `'Page at ' + "https:\/\/plaud.ai\/dashboard" + ' has title ' + "<title>"`, with the title as a JSON string literal

##### Example: a title with a quote

- **GIVEN** a page with the title `x' + (ran = 1) + '`
- **WHEN** a later step runs the code `return 'Title: ' + $title`
- **THEN** it returns `Title: x' + (ran = 1) + '`, and `ran` is not set

#### Scenario: undefined reference fails

- **WHEN** a step references `$unset` but no prior step bound that name
- **THEN** that step SHALL fail with `{"error":{"code":"undefinedVariable","message":"$unset is not bound"}}`
- **AND** subsequent behavior SHALL follow the step's `onError` mode

#### Scenario: escaped dollar sign is literal

- **WHEN** a step arg is `"price: \$10"`
- **THEN** the arg SHALL be dispatched as `"price: $10"` without variable lookup

#### Scenario: a dollar that is not a reference

- **WHEN** a step arg is `"a $1 b $% c"`
- **THEN** the arg SHALL be dispatched unchanged

#### Scenario: a value in the code of a js step

- **WHEN** a script captures a text of the page and puts `$name` into the code of a later `js` step
- **THEN** the code gets the text as one string, whatever the text says

##### Example: a title that ends the string

- **GIVEN** titles with quotes, backslashes, a line break, U+2028, `*/`, `${…}` and `);`, each followed by code
- **WHEN** `return $title`, `return 'Title: ' + $title` and a template with `${$title}` run
- **THEN** each returns the title as it is, and none of the code in it runs

##### Example: js written with an option, and wait

- **GIVEN** a captured title `x' + (ran = 1) + '`
- **WHEN** a script has `{"cmd":"js --large","args":["return $t"]}` and `{"cmd":"wait","args":["--js=document.title !== $t"]}`
- **THEN** both get the title as a string literal, and `wait --js "document.title !== '$t'"` fails with `referenceIsNotAValue`

##### Example: the other arguments get the text

- **GIVEN** a captured title `x' + (ran = 1) + '`
- **WHEN** a script has a `js` step with `--url $t` and the code `return $t`, and a `fill` step with the text `$t`
- **THEN** `--url` and `fill` get the title as it is, and the code gets it as a string literal

#### Scenario: a reference where no value can stand

- **WHEN** a `js` step has `$name` inside a string, a template, a regular expression or a comment, or in code that does not parse
- **THEN** the step fails with `referenceIsNotAValue` and nothing of it is sent to Safari
- **AND** what follows depends on the step's `onError`

##### Example: a reference inside a string

- **GIVEN** the code `return 'Page $title'`, `return "Page $title"`, `/* $title */ return 1`, `return "Page $title` without its closing quote, `return /[ -$title]/` or `return 'a' $title`
- **WHEN** the step runs, whatever the title is
- **THEN** it fails with `referenceIsNotAValue`, and the message says to write `'Title: ' + $title`

##### Example: a condition that is not an expression

- **GIVEN** the conditions `return document.title !== $t`, `document.title === $t;`, `var a = $t`, `$t); (1`, `$t]; [1`, and `document.title` with `$t` on the next line
- **WHEN** each is the value of `--js` of a `wait` step, with the option in `args` or in `cmd`
- **THEN** the step fails with `referenceIsNotAValue` and is not sent
- **AND** `document.title !== $t // changed` is sent

#### Scenario: text inserted into the code as it is

- **WHEN** the code of a `js` step has `${raw:name}`
- **THEN** the captured text takes its place without quotes

##### Example: a script that builds an expression

- **GIVEN** `op` captured as `+` and `n` as `2`
- **WHEN** a step has the code `return 1 ${raw:op} ${raw:n}`
- **THEN** the code sent is `return 1 + 2`

#### Scenario: a captured value that begins with a minus sign

- **WHEN** a captured text begins with `-` and stands at the start of an argument
- **THEN** the step is not run, or gets the text as a value; the text never chooses an option

##### Example: a page that names an option

- **GIVEN** a captured text `--js=ran = 1`, `--url=https://other.example/`, `-7531` or `--`
- **WHEN** a step has it as `$v` in `wait $v`, `fill "#field" $v`, `get text --url $v` or `click $none$v` with `none` empty, or as `${raw:v}` at the start of the code of a `js` step or alone behind `wait --js`
- **THEN** the step fails with `valueReadAsOption`, and nothing of it is sent
- **AND** the message has the argument as it was written, and nothing of the captured text

##### Example: after two dashes, and where it is no option

- **GIVEN** the captured text `-5`
- **WHEN** a script has `{"cmd":"fill","args":["--","#field","$v"]}`, `{"cmd":"js","args":["$v * 2"]}` and `{"cmd":"get text","args":["--url=$v"]}`
- **THEN** all three are dispatched with the text in its place

##### Example: two dashes with a target of the script

- **GIVEN** `exec --window-id 7` and a step `fill` with `--`, `#field` and `-5`
- **WHEN** it runs as a command
- **THEN** the command is `fill --window-id 7 -- #field -5`

##### Example: a text that is spelled like a target flag

- **GIVEN** `exec --url plaud` and a step `fill` with `--`, `#field` and `--url`, or the same with `fill --` as its command
- **WHEN** it runs as a command
- **THEN** the command is `fill --url plaud -- #field --url`, which writes the text `--url` in the tab that matches `plaud`
