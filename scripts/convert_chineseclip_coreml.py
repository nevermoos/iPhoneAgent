#!/usr/bin/env python3
"""Convert OFA-Sys/chinese-clip-vit-base-patch16 to two CoreML mlpackages.

Note: transformers 4.57.6 has a regression where ChineseCLIPModel.get_text_features
reads text_model.pooler_output while text_model is built with add_pooling_layer=False
(=> None). We replicate the *main forward* semantics instead:
  text_embeds  = text_projection(text_model(...).last_hidden_state[:, 0, :])
  image_embeds = visual_projection(vision pooled CLS)
Outputs:
  - chineseclip_vitb16_text.mlpackage  (input_ids[1,52] i32 + attention_mask[1,52] i32 -> text_embeds[1,512])
  - chineseclip_vitb16_image.mlpackage (pixel_values[1,3,224,224] f32(normalized) -> image_embeds[1,512])
"""
import numpy as np
import torch
import torch.nn as nn
import coremltools as ct
from transformers import ChineseCLIPModel, BertTokenizer

SRC = "/tmp/cnclip"
OUT_TEXT = "/tmp/cnclip/chineseclip_vitb16_text.mlpackage"
OUT_IMAGE = "/tmp/cnclip/chineseclip_vitb16_image.mlpackage"
MAX_LEN = 52

print("== loading torch model ==")
model = ChineseCLIPModel.from_pretrained(SRC, local_files_only=True)
model.eval()
tok = BertTokenizer(SRC + "/vocab.txt")


class TextTower(nn.Module):
    def __init__(self, m):
        super().__init__()
        self.m = m

    def forward(self, input_ids, attention_mask):
        out = self.m.text_model(input_ids=input_ids, attention_mask=attention_mask)
        cls = out.last_hidden_state[:, 0, :]
        return self.m.text_projection(cls)


class VisionTower(nn.Module):
    def __init__(self, m):
        super().__init__()
        self.m = m

    def forward(self, pixel_values):
        return self.m.get_image_features(pixel_values=pixel_values)


def torch_text(text):
    enc = tok(text, padding="max_length", truncation=True, max_length=MAX_LEN, return_tensors="pt")
    with torch.no_grad():
        t = TextTower(model)(enc["input_ids"], enc["attention_mask"])
    return enc, t.numpy().ravel()


def torch_image(px):
    with torch.no_grad():
        v = VisionTower(model)(torch.from_numpy(px))
    return v.numpy().ravel()


def cos(a, b):
    a = np.asarray(a, dtype=np.float64).ravel()
    b = np.asarray(b, dtype=np.float64).ravel()
    return float(np.dot(a, b) / (np.linalg.norm(a) * np.linalg.norm(b)))


print("== sanity: torch semantic check ==")
_, e_cat = torch_text("一张猫的照片")
_, e_car = torch_text("一张汽车的照片")
_, e_cat2 = torch_text("猫咪照片")
print(f"  cos(猫, 猫咪照片)={cos(e_cat, e_cat2):.4f}  cos(猫, 汽车)={cos(e_cat, e_car):.4f}")
assert cos(e_cat, e_cat2) > cos(e_cat, e_car), "semantic sanity failed"

print("== tracing ==")
with torch.no_grad():
    ttr = torch.jit.trace(
        TextTower(model).eval(),
        (torch.ones(1, MAX_LEN, dtype=torch.long), torch.ones(1, MAX_LEN, dtype=torch.long)),
        strict=False,
    )
    vtr = torch.jit.trace(
        VisionTower(model).eval(),
        torch.zeros(1, 3, 224, 224, dtype=torch.float32),
        strict=False,
    )

print("== converting text tower ==")
text_mlmodel = ct.convert(
    ttr,
    inputs=[
        ct.TensorType(name="input_ids", shape=(1, MAX_LEN), dtype=np.int32),
        ct.TensorType(name="attention_mask", shape=(1, MAX_LEN), dtype=np.int32),
    ],
    outputs=[ct.TensorType(name="text_embeds")],
    compute_precision=ct.precision.FLOAT16,
    minimum_deployment_target=ct.target.iOS16,
)
text_mlmodel.save(OUT_TEXT)
print("saved", OUT_TEXT)

print("== converting vision tower ==")
image_mlmodel = ct.convert(
    vtr,
    inputs=[ct.TensorType(name="pixel_values", shape=(1, 3, 224, 224), dtype=np.float32)],
    outputs=[ct.TensorType(name="image_embeds")],
    compute_precision=ct.precision.FLOAT16,
    minimum_deployment_target=ct.target.iOS16,
)
image_mlmodel.save(OUT_IMAGE)
print("saved", OUT_IMAGE)

print("== validating text tower (torch vs coreml) ==")
for text in ["一只猫坐在草地上", "海边日落风景照片", "生日蛋糕", "a photo of the beach at sunset"]:
    enc, ref = torch_text(text)
    pred = text_mlmodel.predict({
        "input_ids": enc["input_ids"].numpy().astype(np.int32),
        "attention_mask": enc["attention_mask"].numpy().astype(np.int32),
    })
    got = pred["text_embeds"].ravel()
    c = cos(ref, got)
    print(f"  text={text!r} cos={c:.6f}")
    assert c > 0.99, f"text conversion accuracy too low: {c}"

print("== validating vision tower (torch vs coreml) ==")
rng = np.random.default_rng(0)
for i in range(3):
    px = rng.standard_normal((1, 3, 224, 224)).astype(np.float32)
    ref = torch_image(px)
    got = image_mlmodel.predict({"pixel_values": px})["image_embeds"].ravel()
    c = cos(ref, got)
    print(f"  image#{i} cos={c:.6f}")
    assert c > 0.99, f"image conversion accuracy too low: {c}"

print("== cross-modal sanity (coreml) ==")
enc, _ = torch_text("一张猫的照片")
t_coreml = text_mlmodel.predict({
    "input_ids": enc["input_ids"].numpy().astype(np.int32),
    "attention_mask": enc["attention_mask"].numpy().astype(np.int32),
})["text_embeds"].ravel()
px = rng.standard_normal((1, 3, 224, 224)).astype(np.float32)
v_coreml = image_mlmodel.predict({"pixel_values": px})["image_embeds"].ravel()
print(f"  cos(text='一张猫的照片', random_image) = {cos(t_coreml, v_coreml):.4f} (should be near 0)")

print("ALL DONE")
