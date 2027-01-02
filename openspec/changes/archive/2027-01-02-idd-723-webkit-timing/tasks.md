## 1. Service worker evidence

- [x] 1.1 Reproduce the mismatch on the unmodified release and isolate it from the transfer changes.
- [x] 1.2 Check the real verdict and message against the timing entries available at failure. Preserve independent network and permission checks.
- [x] 1.3 Exercise the missing-entry case with a deterministic fixture and repeat the WebKit scenario.

## Verification

On 97ae76cf the original integration assertion failed in 3 of 14 independent runs. The updated scenario passed 20 consecutive runs. All 82 related command and reader tests and all 19 WebKit and sentinel tests passed. The product makes the same requests and waits as before.
