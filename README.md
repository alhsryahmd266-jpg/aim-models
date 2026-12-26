# aim-models

Model files published here so they can be downloaded with a direct link, one file per release asset.

## models-codm-256

Call of Duty Mobile detector, input 256, classes body and friendly.

- `CODM_256_dynamic_range_quant.tflite` - 9,827,848 bytes, INT8 dynamic-range quantized, output 1344, yolov26s
- `CODM_256_float16.tflite` - 19,050,164 bytes, FP16, same shape and classes

Provenance: both files were extracted unchanged from the `assets/` folder of the official release APK of
[xiangsu1145/Auto-aim_android-yolo](https://github.com/xiangsu1145/Auto-aim_android-yolo), version v1.2.1.
That project is licensed GPL-3.0; these weights are third-party files redistributed under the same licence.
