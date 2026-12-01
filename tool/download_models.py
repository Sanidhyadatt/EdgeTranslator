import os
import shutil
import sys
import time
import urllib.request

TARGET_REL_DIR = os.path.join("android", "ai_models", "src", "main", "assets", "models")

MODELS = [
    # Multilingual SenseVoice Small (INT8) ASR
    {
        "url": "https://huggingface.co/csukuangfj/sherpa-onnx-sense-voice-zh-en-ja-ko-yue-2024-07-17/resolve/main/model.int8.onnx",
        "dest": "asr/sense-voice.int8.onnx",
        "desc": "SenseVoice Small INT8 ASR Model",
    },
    {
        "url": "https://huggingface.co/csukuangfj/sherpa-onnx-sense-voice-zh-en-ja-ko-yue-2024-07-17/resolve/main/tokens.txt",
        "dest": "asr/sense-voice-tokens.txt",
        "desc": "SenseVoice Multilingual Tokens",
    },
    # Silero VAD
    {
        "url": "https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/silero_vad.onnx",
        "dest": "silero_vad.onnx",
        "desc": "Silero VAD ONNX Model",
    },
    # MarianMT NMT English -> Japanese
    {
        "url": "https://huggingface.co/Kadonox/fugumt-en-ja-onnx/resolve/main/onnx/encoder_model_quantized.onnx",
        "dest": "nmt_en_ja/encoder_model_quantized.onnx",
        "desc": "MarianMT EN->JA Quantized Encoder",
    },
    {
        "url": "https://huggingface.co/Kadonox/fugumt-en-ja-onnx/resolve/main/onnx/decoder_model_quantized.onnx",
        "dest": "nmt_en_ja/decoder_model_quantized.onnx",
        "desc": "MarianMT EN->JA Quantized Decoder",
    },
    {
        "url": "https://huggingface.co/Kadonox/fugumt-en-ja-onnx/resolve/main/source.spm",
        "dest": "nmt_en_ja/source.spm",
        "desc": "MarianMT EN->JA Source SPM",
    },
    {
        "url": "https://huggingface.co/Kadonox/fugumt-en-ja-onnx/resolve/main/vocab.json",
        "dest": "nmt_en_ja/vocab.json",
        "desc": "MarianMT EN->JA Vocabulary",
    },
    # MarianMT NMT Japanese -> English
    {
        "url": "https://huggingface.co/Xenova/opus-mt-ja-en/resolve/main/onnx/encoder_model_quantized.onnx",
        "dest": "nmt_ja_en/encoder_model_quantized.onnx",
        "desc": "MarianMT JA->EN Quantized Encoder",
    },
    {
        "url": "https://huggingface.co/Xenova/opus-mt-ja-en/resolve/main/onnx/decoder_model_quantized.onnx",
        "dest": "nmt_ja_en/decoder_model_quantized.onnx",
        "desc": "MarianMT JA->EN Quantized Decoder",
    },
    {
        "url": "https://huggingface.co/Xenova/opus-mt-ja-en/resolve/main/source.spm",
        "dest": "nmt_ja_en/source.spm",
        "desc": "MarianMT JA->EN Source SPM",
    },
    {
        "url": "https://huggingface.co/Xenova/opus-mt-ja-en/resolve/main/vocab.json",
        "dest": "nmt_ja_en/vocab.json",
        "desc": "MarianMT JA->EN Vocabulary",
    },
    # MeloTTS Japanese TTS (English TTS uses native OS flutter_tts)
    {
        "url": "https://huggingface.co/qqder/vits-melo-tts-ja/resolve/main/model.onnx",
        "dest": "tts_ja/model.onnx",
        "desc": "MeloTTS Japanese VITS Model",
    },
    {
        "url": "https://huggingface.co/qqder/vits-melo-tts-ja/resolve/main/tokens.txt",
        "dest": "tts_ja/tokens.txt",
        "desc": "MeloTTS Japanese Tokens",
    },
    {
        "url": "https://huggingface.co/qqder/vits-melo-tts-ja/resolve/main/lexicon.txt",
        "dest": "tts_ja/lexicon.txt",
        "desc": "MeloTTS Japanese Lexicon",
    },
]

OBSOLETE_DIRS = [
    "tts_en",
]

OBSOLETE_FILES = [
    "tiny-encoder.int8.onnx",
    "tiny-decoder.int8.onnx",
    "tiny-tokens.txt",
    "tts_ja/model (1).onnx",
    "tts_ja/tokens (2).txt",
    "nmt_en_ja/target.spm",
    "nmt_en_ja/tokenizer_config.json",
    "nmt_ja_en/target.spm",
    "nmt_ja_en/tokenizer_config.json",
]


def _migrate_legacy_filenames(target_models_dir: str) -> None:
    migrations = [
        ("tts_ja/model (1).onnx", "tts_ja/model.onnx"),
        ("tts_ja/tokens (2).txt", "tts_ja/tokens.txt"),
    ]
    for src_rel, dst_rel in migrations:
        src = os.path.join(target_models_dir, src_rel.replace("/", os.sep))
        dst = os.path.join(target_models_dir, dst_rel.replace("/", os.sep))
        if os.path.exists(src) and not os.path.exists(dst):
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            os.replace(src, dst)
            print(f"  [MIGRATE] {src_rel} -> {dst_rel}")


def cleanup_unused_files(target_models_dir: str) -> None:
    for rel_dir in OBSOLETE_DIRS:
        path = os.path.join(target_models_dir, rel_dir.replace("/", os.sep))
        if os.path.isdir(path):
            shutil.rmtree(path, ignore_errors=True)
            print(f"  [CLEAN] Removed unused directory: {rel_dir}/")

    for rel_file in OBSOLETE_FILES:
        path = os.path.join(target_models_dir, rel_file.replace("/", os.sep))
        if os.path.isfile(path):
            os.remove(path)
            print(f"  [CLEAN] Removed unused file: {rel_file}")


def download_file(url: str, dest_path: str, desc: str) -> None:
    os.makedirs(os.path.dirname(dest_path), exist_ok=True)

    if os.path.exists(dest_path) and os.path.getsize(dest_path) > 0:
        # Preserve local quantized/deduplicated ONNX artifacts without re-downloading.
        local_size = os.path.getsize(dest_path)
        if dest_path.endswith(".onnx") and _is_locally_optimized_onnx(dest_path):
            print(f"  [SKIP] {desc} already optimized locally ({local_size / (1024 * 1024):.2f} MB).")
            return

    headers = {"User-Agent": "Mozilla/5.0"}
    req = urllib.request.Request(url, headers=headers)

    remote_size = None
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            content_length = resp.headers.get("Content-Length")
            if content_length:
                remote_size = int(content_length)
    except Exception as e:
        print(f"  [WARN] Failed to get content-length for {desc}: {e}")

    if os.path.exists(dest_path):
        local_size = os.path.getsize(dest_path)
        if remote_size is not None and local_size == remote_size:
            print(f"  [SKIP] {desc} already downloaded ({local_size / (1024 * 1024):.2f} MB).")
            return
        if remote_size is None and local_size > 0:
            print(f"  [SKIP] {desc} already exists ({local_size / (1024 * 1024):.2f} MB).")
            return

    tmp_path = dest_path + ".tmp"
    print(f"  [DOWNLOAD] {desc} -> {dest_path}")
    if remote_size:
        print(f"             Size: {remote_size / (1024 * 1024):.2f} MB")

    start_time = time.time()
    req = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(req, timeout=30) as resp, open(tmp_path, "wb") as out_file:
        downloaded = 0
        last_log = time.time()
        while True:
            chunk = resp.read(256 * 1024)
            if not chunk:
                break
            out_file.write(chunk)
            downloaded += len(chunk)
            now = time.time()
            if now - last_log > 1.0 or (remote_size and downloaded >= remote_size):
                pct = f"({(downloaded / remote_size * 100):.1f}%)" if remote_size else ""
                mb = downloaded / (1024 * 1024)
                speed = mb / max(0.1, now - start_time)
                sys.stdout.write(f"\r             Progress: {mb:.2f} MB {pct} [{speed:.2f} MB/s]")
                sys.stdout.flush()
                last_log = now

    print()
    if os.path.exists(dest_path):
        os.remove(dest_path)
    os.rename(tmp_path, dest_path)
    total_time = time.time() - start_time
    final_size = os.path.getsize(dest_path)
    print(f"  [COMPLETE] {desc} in {total_time:.1f}s ({final_size / (1024 * 1024):.2f} MB)\n")


def _is_locally_optimized_onnx(path: str) -> bool:
    norm = path.replace("\\", "/")
    size = os.path.getsize(path)
    if norm.endswith("nmt_en_ja/decoder_model_quantized.onnx") and size < 60 * 1024 * 1024:
        return True
    if norm.endswith("tts_ja/model.onnx") and size < 80 * 1024 * 1024:
        return True
    return False


def deduplicate_en_ja_shared_weight(decoder_path: str) -> None:
    if not os.path.exists(decoder_path) or os.path.getsize(decoder_path) < 60 * 1024 * 1024:
        return

    try:
        import onnx
        from onnx import helper
    except ImportError:
        print("  [WARN] Skipping EN->JA decoder deduplication (onnx package not installed).")
        return

    model = onnx.load(decoder_path)
    init_names = {t.name for t in model.graph.initializer}
    required = {
        "model.shared.weight",
        "model.shared.weight_quantized",
        "model.shared.weight_scale",
        "model.shared.weight_zero_point",
    }
    if not required.issubset(init_names):
        return

    transpose_idx = None
    for idx, node in enumerate(model.graph.node):
        if (
            node.op_type == "Transpose"
            and list(node.input) == ["model.shared.weight"]
            and list(node.output) == ["model.shared.weight_transposed"]
        ):
            transpose_idx = idx
            break

    if transpose_idx is None:
        return

    transpose_node = model.graph.node[transpose_idx]
    transpose_node.input[0] = "model.shared.weight_quantized"
    transpose_node.output[0] = "model.shared.weight_transposed_quantized"

    deq_node = helper.make_node(
        "DequantizeLinear",
        [
            "model.shared.weight_transposed_quantized",
            "model.shared.weight_scale",
            "model.shared.weight_zero_point",
        ],
        ["model.shared.weight_transposed"],
        name="model.shared.weight_transposed_DequantizeLinear",
    )
    model.graph.node.insert(transpose_idx + 1, deq_node)

    kept_inits = [t for t in model.graph.initializer if t.name != "model.shared.weight"]
    del model.graph.initializer[:]
    model.graph.initializer.extend(kept_inits)

    before_mb = os.path.getsize(decoder_path) / (1024 * 1024)
    tmp_path = decoder_path + ".tmp"
    onnx.save(model, tmp_path)
    os.replace(tmp_path, decoder_path)
    after_mb = os.path.getsize(decoder_path) / (1024 * 1024)
    print(f"  [OPTIMIZE] EN->JA decoder shared weight deduplicated: {before_mb:.2f} MB -> {after_mb:.2f} MB")


def compress_vits_weights_int8(model_path: str) -> None:
    if not os.path.exists(model_path) or os.path.getsize(model_path) < 80 * 1024 * 1024:
        return

    try:
        import numpy as np
        import onnx
        from onnx import TensorProto, helper, numpy_helper
    except ImportError:
        print("  [WARN] Skipping tts_ja INT8 compression (onnx/numpy packages not installed).")
        return

    model = onnx.load(model_path)
    new_inits = []
    deq_nodes = []

    for init in model.graph.initializer:
        arr = numpy_helper.to_array(init)
        if init.data_type == TensorProto.FLOAT and arr.size >= 1024 and arr.ndim >= 2:
            orig_name = init.name
            q_name = orig_name + "_i8"
            s_name = orig_name + "_scale"
            zp_name = orig_name + "_zp"
            deq_out = orig_name + "_deq"

            flat = arr.reshape(arr.shape[0], -1)
            max_abs = np.maximum(np.max(np.abs(flat), axis=1), 1e-8).astype(np.float32)
            scale = (max_abs / 127.0).astype(np.float32)
            scale_view = scale.reshape((arr.shape[0],) + (1,) * (arr.ndim - 1))
            q = np.clip(np.round(arr / scale_view), -127, 127).astype(np.int8)
            zp = np.zeros((arr.shape[0],), dtype=np.int8)

            for node in model.graph.node:
                for idx, inp in enumerate(node.input):
                    if inp == orig_name:
                        node.input[idx] = deq_out

            new_inits.append(numpy_helper.from_array(q, name=q_name))
            new_inits.append(numpy_helper.from_array(scale, name=s_name))
            new_inits.append(numpy_helper.from_array(zp, name=zp_name))
            deq_nodes.append(
                helper.make_node("DequantizeLinear", [q_name, s_name, zp_name], [deq_out], axis=0)
            )
        else:
            new_inits.append(init)

    if not deq_nodes:
        return

    del model.graph.initializer[:]
    model.graph.initializer.extend(new_inits)
    for idx, node in enumerate(deq_nodes):
        model.graph.node.insert(idx, node)

    before_mb = os.path.getsize(model_path) / (1024 * 1024)
    tmp_path = model_path + ".tmp"
    onnx.save(model, tmp_path)
    os.replace(tmp_path, model_path)
    after_mb = os.path.getsize(model_path) / (1024 * 1024)
    print(f"  [OPTIMIZE] tts_ja INT8 per-channel compression: {before_mb:.2f} MB -> {after_mb:.2f} MB")


def main():
    base_dir = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
    target_models_dir = os.path.join(base_dir, TARGET_REL_DIR)
    print("=" * 60)
    print("EdgeTranslator AI Pack Model Downloader & Optimizer")
    print(f"Target Directory: {target_models_dir}")
    print("=" * 60)

    _migrate_legacy_filenames(target_models_dir)
    cleanup_unused_files(target_models_dir)

    total_models = len(MODELS)
    for idx, item in enumerate(MODELS, 1):
        dest_path = os.path.join(target_models_dir, item["dest"].replace("/", os.sep))
        print(f"[{idx}/{total_models}] {item['desc']}...")
        download_file(item["url"], dest_path, item["desc"])

    print("[+] Optimizing ONNX models for mobile footprint...")
    deduplicate_en_ja_shared_weight(
        os.path.join(target_models_dir, "nmt_en_ja", "decoder_model_quantized.onnx")
    )
    compress_vits_weights_int8(
        os.path.join(target_models_dir, "tts_ja", "model.onnx")
    )

    print("=" * 60)
    print("All AI pack models successfully prepared and optimized!")
    print("=" * 60)


if __name__ == "__main__":
    main()
