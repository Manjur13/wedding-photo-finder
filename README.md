<p align="center">
  <img src="Assets/icon-1024.png" width="128" alt="Wedding Photo Finder icon">
</p>

<h1 align="center">Wedding Photo Finder</h1>

<p align="center">
  Find every photo of anyone in your wedding — in seconds, entirely on your Mac.<br>
  An open-source project from <a href="https://producthiveai.com">ProductHiveAI</a>.
</p>

---

After a wedding, the photographer hands over thousands of photos on a pendrive. Then every
relative asks the same thing: *"Can you send me my photos?"* Scrolling through 5,000 pictures
for each family takes days.

**Wedding Photo Finder** fixes that. Point it at the pendrive, show it one photo of a person,
and it pulls out every picture they appear in — then turns them into a beautiful album or a
WhatsApp-ready folder.

## Features

- **Find anyone by face** — click, drop or paste (⌘V) a photo of a person, pick their face, and
  get every photo they're in. Pick several people at once to find group photos.
- **100% on-device and private** — face detection and recognition run locally with Apple
  Vision and Core ML. No uploads, no accounts, no internet needed.
- **Built for real wedding albums** — scans pendrives and folders with thousands of photos.
  The first scan is cached, so every search after that is instant.
- **Strict or Loose matching**, plus a *maybe* pile for side profiles and partly hidden faces —
  tap the ones that are really them.
- **Make a wedding album** — turn the results into an elegant PDF album, in the order the
  photos were taken, with three designs: *Blush Floral*, *Classic Ivory* and *Indian Royal*.
  Bride, groom, date and place are remembered for next time.
- **Pro touch-up** — optional one-click improvement of light, colour, skin and crop.
- **Share easily** — export a folder per person, sized for WhatsApp.

## Requirements

- macOS 14 (Sonoma) or later
- Apple silicon recommended
- Xcode 15+ / Swift 5.10 to build

## Build and run

The face-recognition model is not stored in this repository. Generate it once:

```bash
python3 -m venv .venv && source .venv/bin/activate
pip install torch facenet-pytorch coremltools pillow numpy
python tools/convert_facenet.py Models/FaceNet.mlpackage
```

Then build the app:

```bash
./build_app.sh
open "Wedding Photo Finder.app"
```

`build_app.sh` compiles a release build with Swift Package Manager, bundles the model and icon,
and ad-hoc signs the app so it runs on your Mac.

## How it works

1. **Index** — every photo in the chosen folders is scanned once. Apple Vision finds faces;
   each face is aligned, cropped and turned into a 512-number "face print" by a FaceNet model
   running on Core ML. Prints are cached on disk.
2. **Search** — the face you pick becomes a reference print. Photos are ranked by how close
   their faces are to it. Strict and Loose change the match threshold.
3. **Deliver** — matches can be touched up, exported per person, or laid out as a PDF album.

## Credits

- Face embeddings: [facenet-pytorch](https://github.com/timesler/facenet-pytorch)
  (InceptionResnetV1, VGGFace2 weights), converted to Core ML with `coremltools`.
  The pretrained weights are downloaded by the conversion script and are subject to their
  own terms; check them before distributing a build that includes the model.
- Face detection: Apple Vision.

## License

[MIT](LICENSE) © 2026 ProductHiveAI
