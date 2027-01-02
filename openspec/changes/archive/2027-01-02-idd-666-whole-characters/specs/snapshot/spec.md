## ADDED Requirements

### Requirement: One broken character does not hide a page

A text that a snapshot takes from a page can have one half of a surrogate pair: the text was cut in the middle of an emoji, or the page wrote it so. Such a half SHALL become U+FFFD, in the text and with `--json`, and everything else SHALL be listed.

#### Scenario: A text is cut in the middle of an emoji

- **WHEN** the value of a field has 39 letters and then an emoji, and the listing takes the first 40 units of it
- **THEN** the field is listed with the 39 letters and U+FFFD, and the other elements are listed as well

#### Scenario: A whole emoji

- **WHEN** a label has an emoji that is not cut
- **THEN** it is listed as it is
