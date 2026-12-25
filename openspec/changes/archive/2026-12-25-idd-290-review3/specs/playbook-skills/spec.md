## MODIFIED Requirements

### Requirement: The playbook for forms

The playbook `forms-fill` SHALL have steps of its own for Google Forms and for an ordinary HTML form, because a choice is made, read back and confirmed in different ways (#290). For each answer it SHALL read the whole value back from the field itself; the page snapshot shows no text of a paragraph question and only the beginning of a long answer. In both kinds of forms it SHALL look for a CAPTCHA before the form is sent, in the HTML of the form and by a count of elements that belong to one, because the snapshot prints no names, pictures or frames. After sending, it SHALL read the result in the tab that has it, and not in whichever tab the window shows: for an ordinary form that tab is named by its window and its position there, because the answer often has another address, and the text of the page is read too, because the snapshot leaves out a text of 200 characters and more; a Google Form keeps the form ID in its address and is named by that. A control for which no way is known, such as a dropdown of Google Forms, SHALL be left to the user. A CAPTCHA, or another check that a person is there, SHALL be left to the user together with the sending that it belongs to, also when the code stands on the page as text.

No executable check: the skills are in the plugin repository, where `test_the_form_playbook_covers_both_kinds_and_leaves_captchas_to_the_user` of `tests/safari-browser/test_guidance.py` checks the two sets of steps, how a CAPTCHA is looked for before the filling in, that the field and the button are handed over together, and which tab the result is read in; `test_the_form_playbook_leaves_to_the_user_what_is_theirs` checks that both kinds of forms have the same search for a CAPTCHA before the button; and `test_an_answer_is_read_back_from_the_field_that_it_went_into` checks the command that reads each answer back.

#### Scenario: A form with a CAPTCHA

- **WHEN** the form has a field for a CAPTCHA
- **THEN** the playbook fills in and checks the other fields, and hands that field and the button to the user

Who does what:

| Part of the form | Done by |
| ---------------- | ------- |
| name, session, country | the playbook, each read back |
| the code that the page shows as text | the user |
| a check in a frame, or a field that only its name in the HTML tells to be one | the user |
| the button of a form with such a code | the user |
| the button of a form without one | the playbook, if the request authorizes the sending |
