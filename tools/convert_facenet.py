import importlib.util, glob, os, sys, torch, numpy as np, coremltools as ct
import types
pkg = os.path.dirname(glob.glob(os.path.join(sys.prefix, "lib/python*/site-packages/facenet_pytorch/__init__.py"))[0])
for name, path in [("facenet_pytorch", pkg), ("facenet_pytorch.models", pkg + "/models")]:
    mod = types.ModuleType(name); mod.__path__ = [path]; sys.modules[name] = mod   # skip __init__ (needs torchvision)
from facenet_pytorch.models import inception_resnet_v1 as m
model = m.InceptionResnetV1(pretrained="vggface2").eval()   # downloads weights from the facenet-pytorch GitHub release
ex = torch.rand(1, 3, 160, 160) * 2 - 1
traced = torch.jit.trace(model, ex)
ml = ct.convert(
    traced,
    inputs=[ct.ImageType(name="face", shape=(1, 3, 160, 160), scale=1/128.0, bias=[-127.5/128.0]*3, color_layout=ct.colorlayout.RGB)],
    outputs=[ct.TensorType(name="embedding")],
    minimum_deployment_target=ct.target.macOS14,
    compute_precision=ct.precision.FLOAT16,
)
ml.short_description = "FaceNet InceptionResnetV1 (VGGFace2) face embedding, 512-d, L2-normalized"
out = sys.argv[1]
ml.save(out)
# sanity check: torch vs coreml on same random image
from PIL import Image
arr = (np.random.rand(160,160,3)*255).astype(np.uint8)
t = torch.from_numpy(arr).permute(2,0,1).float().unsqueeze(0); t = (t-127.5)/128
ref = model(t).detach().numpy()[0]
got = ml.predict({"face": Image.fromarray(arr)})["embedding"][0]
print("cosine torch vs coreml:", float(np.dot(ref, got)/np.linalg.norm(ref)/np.linalg.norm(got)))
