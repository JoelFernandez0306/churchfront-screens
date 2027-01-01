# Guide tools

- `build_pdf.py <folder>`: makes the how-to guide PDF from the README in that folder (`python3 Tools/guide/build_pdf.py .`).
  Needs `pip install markdown pypdf` and Chrome.
- `tour.swift`: opens an app, presses its buttons through macOS accessibility and photographs it, following a list of
  steps (`lights.txt`, `lyrics.txt`, `screens.txt`). The step words are explained at the top of the file.
- `prepare.py`: makes the throwaway demo libraries the tours use: synthesized sound, drawn backgrounds and public-domain
  songs. Nothing real is shown.

The "Guide pictures" workflow (Actions, Run workflow, pick the app) runs a tour on a GitHub Mac with the newest released app, or with this branch when "from_branch" is ticked, and
prints each picture in its log between `BEGIN` and `END` lines, as base64. `get_pictures.py <log file> <folder>` saves
them. Then crop them as needed, put them in the app's `guide` folder and make the PDF again.

On your own Mac, build it with `swiftc -O Tools/guide/tour.swift -o /tmp/tour`, allow Terminal under System Settings,
Privacy and Security, Accessibility and Screen Recording, and run it on a steps file. Outputs stay off in the demo
library, so no display is taken over.
