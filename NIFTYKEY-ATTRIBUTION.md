# NiftyKey attribution

Deeper's keyboard engine is based on the MIT-licensed NiftyKey project:

- Upstream: https://github.com/mjlabe/niftykey
- Upstream revision used: 5a50d6ee4ea8f28596fa7e5bc361d83439022a81
- License: MIT
- The original license notice is preserved at `NiftyKeyBase/LICENSE`.

The vendored UIKit input controller, SwiftUI keyboard views, keyboard input coordinator, shared key/layout models, theme engine, and their package tests are adapted for Deeper.

Deeper-specific additions are kept separate: Russian/English layout switching, Deeper's bundled offline RU/EN suggestion indexes, local clipboard history, on-device proofreader models, and Apple Translation on-device integration.
