# How these two models were made

Every number below is from the run that produced the files in this release. Nothing here is an estimate.

## 1. The data

- Source project: `aipubg/pubg-lmzib` on Roboflow Universe, public, licence CC BY 4.0.
- It was **forked** into a personal workspace with Universe's "Fork Dataset" (choose destination workspace,
  then Fork Dataset). The fork copies images and annotations; it does not copy the trained model.
- Forked project: `ahmeds-workspace-kteya/pubg-lmzib-qvikh`.
- Images: **1501**. Classes: **9** (`ADS, car, crosshair, gun, head, nameplate, parachute, person, wounded`).

## 2. The training run

| Setting | Value |
| --- | --- |
| Architecture | YOLO26, size **Nano** (2,376,591 parameters, 5.3 GFLOPs) |
| Image size | **640** |
| Split | train **1052** / valid **301** / test **148** (70/20/10, made by Roboflow) |
| Preprocessing | auto-orient only |
| Augmentation | none |
| Wall time | **884 s**, from the Roboflow API (start 18:27:36 UTC, end 18:42:20 UTC) |
| Epochs | Roboflow's default schedule for this architecture; the API for this run does not expose the epoch count, so none is claimed here |

Metrics as reported by Roboflow for the run:

- Version endpoint: mAP **69.36**, precision **77.20**, recall **67.20**.
- The same version in the project's version list shows **78.9% mAP@50**. Both are reported as they appear;
  this file does not try to reconcile the two places Roboflow shows the number.

## 3. From weights to TFLite

The trained weights download as a PyTorch file only; Roboflow offers no ONNX or TFLite export for a trained
model. The steps, in order:

1. `GET https://api.roboflow.com/{workspace}/{project}/{version}/ptFile?api_key=...` returns a signed URL for
   `weights.pt`. Downloaded file: **5,402,501 bytes**.
2. The checkpoint is a pickle. It was **not** opened with `torch.load(weights_only=False)`. It was loaded with
   `weights_only=True` after allow-listing exactly the classes the file names, twenty of them, all
   `ultralytics.nn.*` and `torch.nn.*` model classes, through `torch.serialization.add_safe_globals`. No
   builtins, no `os`, no `exec`.
3. ONNX export with Ultralytics' own exporter (`Exporter(overrides={'format':'onnx','imgsz':S,'batch':1})`),
   opset 12, batch 1:
   - 640: `[1,3,640,640]` to `[1,13,8400]`, **9,753,797 bytes**
   - 320: `[1,3,320,320]` to `[1,13,2100]`, **9,627,793 bytes**
4. TFLite. The first attempt converted that ONNX with `onnx2tf`; it produced a working graph but with **11
   `FlexSplitV` custom operations**, which need the TensorFlow Select delegate and would not load in a plain
   LiteRT app, so that path was dropped. The files published here come from Ultralytics' **LiteRT export**
   (`format='litert'`, `litert_torch`), which emits builtin TFLite operations only:
   - 640: **9,828,101 bytes**, no custom ops
   - 320: **9,752,501 bytes**, no custom ops

## 4. The sidecar .json

The host app reads a description next to the model file (`<model>.json`, or `model.json` in the same folder).
Roles are given in class order, so the nine classes map like this:

```json
{ "roles": ["ignore", "ignore", "ignore", "ignore", "head", "ignore", "ignore", "body", "ignore"],
  "endToEnd": false,
  "inputSize": 640 }
```

`endToEnd` is false because the export is the raw head `[1,13,N]` and the app removes duplicates itself.
`inputSize` is 640 or 320 to match the file it sits beside.

## 5. Checking a file yourself

One command, no account needed. It downloads the 640 model, prints its shapes, and fails loudly if they are
not the ones stated above:

```bash
pip install tflite
python - <<'PY'
import urllib.request, tflite
url = "https://github.com/alhsryahmd266-jpg/aim-models/releases/download/fps-player-detector/fps_player_detector_yolo26n_640.tflite"
open("m.tflite","wb").write(urllib.request.urlopen(url).read())
m = tflite.Model.GetRootAsModel(open("m.tflite","rb").read(), 0)
sg = m.Subgraphs(0)
i = sg.Tensors(sg.Inputs(0)); o = sg.Tensors(sg.Outputs(0))
ins = [i.Shape(j) for j in range(i.ShapeLength())]
outs = [o.Shape(j) for j in range(o.ShapeLength())]
print("input", ins, "output", outs)
assert ins == [1,3,640,640] and outs == [1,13,8400]
print("ok")
PY
```

A real inference check on a screenshot, with `tensorflow` installed:

```python
import numpy as np, tensorflow as tf
it = tf.lite.Interpreter(model_path="m.tflite"); it.allocate_tensors()
i, o = it.get_input_details()[0], it.get_output_details()[0]
img = tf.image.resize(tf.io.decode_image(tf.io.read_file("frame.jpg"), channels=3), [640,640]).numpy()/255.0
it.set_tensor(i['index'], np.transpose(img,(2,0,1))[None]); it.invoke()
y = it.get_tensor(o['index'])[0]          # [13, 8400]
print("best score", float(y[4:,:].max()))
```

## 6. Licence and attribution

- Weights: Ultralytics YOLO26, **AGPL-3.0**. See `LICENSE`.
- Dataset: `aipubg/pubg-lmzib`, **CC BY 4.0**; attribute the `aipubg` workspace on redistribution.
