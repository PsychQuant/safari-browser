## Why

The third review of `open --new-window --profile` (#490) found that a daemon that stopped, or a lost connection, was reported as a menu that was too slow; that an example wrote the profile in other quotes than the program; and that a window was named as the likely one while another new window had no readable id.

## What Changes

- The error says that no answer from the menu arrived, and gives the reason.
- Beside a window whose id cannot be read, no other window is named.
- The example has the quotes that the program prints.

## Impact

- Affected specs: page-visibility
- Affected code: Sources/SafariBrowser/Utilities/ProfileWindow.swift
