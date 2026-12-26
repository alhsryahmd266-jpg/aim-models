# aim-models

Model files published here so they can be downloaded with a direct link, one file per release asset.
Nothing here is affiliated with, endorsed by, or supported by any game publisher.

## mobile-shooter-detector-256

Mobile-shooter player detector, input 256, classes body and friendly. Two quantizations of the same graph.

- `mobile_shooter_detector_256_int8.tflite` - 9,827,848 bytes, INT8 dynamic-range quantized, output 1344, yolov26s
- `mobile_shooter_detector_256_float16.tflite` - 19,050,164 bytes, FP16, same shape and classes

Provenance: both files are byte-identical copies of the `assets/` files shipped in the official release APK of
[xiangsu1145/Auto-aim_android-yolo](https://github.com/xiangsu1145/Auto-aim_android-yolo), version v1.2.1.
That project is licensed GPL-3.0; these weights are third-party files redistributed under the same licence.
Renamed only, no conversion.

## fps-player-detector

Player detector trained on mobile FPS gameplay screenshots. Two input sizes, same weights.

| Asset | Bytes | Input | Output |
| --- | --- | --- | --- |
| `fps_player_detector_yolo26n_640.tflite` | 9,828,101 | `[1,3,640,640]` float32 | `[1,13,8400]` |
| `fps_player_detector_yolo26n_320.tflite` | 9,752,501 | `[1,3,320,320]` float32 | `[1,13,2100]` |
| `fps_player_detector_yolo26n_640.json` / `..._320.json` | 137 each | - | sidecar description for the host app |

Classes: `0 ADS, 1 car, 2 crosshair, 3 gun, 4 head, 5 nameplate, 6 parachute, 7 person, 8 wounded`.
Raw YOLO26 head, centre-form boxes normalised to 0..1, no NMS baked in.

- Base weights: Ultralytics YOLO26n (AGPL-3.0), trained at 640 px on 1501 mobile FPS gameplay screenshots,
  9 classes. Full recipe, real numbers and a one-command check: [`TRAINING.md`](TRAINING.md).
- Dataset: `aipubg/pubg-lmzib` on Roboflow Universe, **CC BY 4.0**; attribution to the `aipubg` workspace
  must stay with any redistribution. https://universe.roboflow.com/aipubg/pubg-lmzib
- Licence of the weights: **AGPL-3.0**, inherited from Ultralytics. Redistribution, or use inside a program
  offered over a network, carries AGPL-3.0 obligations: publish the corresponding source or hold a
  commercial Ultralytics licence. See `LICENSE`.
- The 320 model is the same weights exported at 320: faster, less accurate.
