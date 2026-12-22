# Flat heads (proposal, not used by the app yet)

The sixteen profile heads redrawn as flat paper cut-outs, for the owner to look at beside the sculpted
ones in `ios/Native/Rooms/Resources/Heads`. Nothing in the app reads this folder.

- `head0.png` to `head15.png`: 512 px, same numbering as the sculpted set, so head N here is the same
  character as head N there. Each keeps its own head colour and circle colour.
- `heads.json`: for each head, the traced outline (an SVG path in a 512 by 512 box), the eye boxes
  (x, y, width, height), and the three colours. The website draws its versions from the same outlines.

If the owner decides to use them in the app, keep the numbering so nobody's character changes.
