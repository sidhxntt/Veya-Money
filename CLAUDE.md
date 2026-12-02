# Veya Money

- Follow `DESIGN.md` for all UI. Each tab has its own look (Plan: Knead, Logger: Till, Groups: Almanac); reuse that tab's kit instead of inventing new styles.
- The project and targets are VeyaMoney, the bundle ID is `in.veyastudio.veyamoney` and links are `veyamoney://`; the name people see is Veya Money, and the assistant is Wren.
- Every piece of data comes from the backend (`server/`). There is no sample data in the app.
- Setup, commands and project notes are in `README.md`; the app's history and the owner's rules are in `client/HANDOFF.md`.

## Editing and building
- Re-read each file right before writing it: files can change between edits (another session or a hand fix). Never write a file back from an older copy.
- Swift 6 build rules:
  1. Any `Animatable` view: `nonisolated var animatableData`. A hand-written `==` on a view: `nonisolated static func ==`.
  2. Give long number or animation expressions explicit types (`let x: Double = …`, `let move: Animation? = …`) so they type-check in time.
  3. A find-and-replace on a token (`Theme.lime`) also hits longer names (`Theme.limeSoft`); check the build after one.
  4. The simulator has no camera: anything that scans must handle a missing capture device and offer the photo picker.
- Check with `make build` from the repo root before you stop.
- Don't edit `client/VeyaMoney.xcodeproj`: it's regenerated on every build from `client/project.yml`.
