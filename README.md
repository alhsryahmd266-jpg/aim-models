# aim-models

Model files published here so they can be downloaded with a direct link, one file per release asset.

## models-codm-256

Call of Duty Mobile detector, input 256, classes body and friendly.

- `CODM_256_dynamic_range_quant.tflite` - 9,827,848 bytes, INT8 dynamic-range quantized, output 1344, yolov26s
- `CODM_256_float16.tflite` - 19,050,164 bytes, FP16, same shape and classes

Provenance: both files were extracted unchanged from the `assets/` folder of the official release APK of
[xiangsu1145/Auto-aim_android-yolo](https://github.com/xiangsu1145/Auto-aim_android-yolo), version v1.2.1.
That project is licensed GPL-3.0; these weights are third-party files redistributed under the same licence.

## pubg-player-yolo26n

PUBG-Mobile-trained player detector, for a PUBG-like **offline** game. Not affiliated with,
endorsed by, or supported by PUBG, Tencent or Krafton. / كاشف لاعبين مدرَّب على ببجي موبايل،
للاستخدام في لعبة أوفلاين شبيهة بببجي، وغير تابعة لـPUBG أو Tencent أو Krafton ولا مدعومة منهم.

| Asset | Bytes | Input | Output |
| --- | --- | --- | --- |
| `pubg_player_640.tflite` | 9,828,101 | `[1,3,640,640]` float32 | `[1,13,8400]` |
| `pubg_player_320.tflite` | 9,752,501 | `[1,3,320,320]` float32 | `[1,13,2100]` |
| `pubg_player_640.json` / `pubg_player_320.json` | 137 each | - | sidecar description for the host app |

Classes: `0 ADS, 1 car, 2 crosshair, 3 gun, 4 head, 5 nameplate, 6 parachute, 7 person, 8 wounded`.
Raw YOLO26 head, centre-form boxes normalised to 0..1, no NMS baked in.

- Base weights: Ultralytics YOLO26n (AGPL-3.0), trained 640 px on 1501 images, 9 classes.
- Dataset: `aipubg/pubg-lmzib` on Roboflow Universe, **CC BY 4.0** — attribution to the
  `aipubg` workspace must stay with any redistribution.
  https://universe.roboflow.com/aipubg/pubg-lmzib
- Licence of the weights: **AGPL-3.0**, inherited from Ultralytics. Redistribution, or use
  inside a program offered over a network, carries AGPL-3.0 obligations: publish the
  corresponding source or hold a commercial Ultralytics licence. See `LICENSE`.
- The 320 model is the same weights exported at 320: faster, less accurate.
