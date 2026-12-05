"""Merge the LoRA into the 16-bit base model, save it, and (optionally) upload the whole folder to the HF Hub.
Kaggle:  MERGE_DEVICE=cpu OUT_DIR=/tmp/merged python merge_lora.py      (default)
Laptop:  MERGE_DEVICE=cuda PUSH=0 python merge_lora.py                  (8 GB GPU + CPU spill)
"""
import os

import torch
from huggingface_hub import HfApi
from peft import PeftModel
from transformers import AutoModelForCausalLM, AutoTokenizer

BASE_MODEL = "google/gemma-4-E4B-it"
ADAPTER_REPO = "AchrafYoussef/gemma4-mediassist-lora"
ADAPTER_SUBFOLDER = "ckpt/shard_0000/checkpoint-2400"       # or "adapter_latest"
MERGED_REPO = "AchrafYoussef/gemma4-mediassist-merged"
OUT = os.environ.get("OUT_DIR", "merged")
DEVICE = os.environ.get("MERGE_DEVICE", "cpu")
PUSH = os.environ.get("PUSH", "1") == "1"
token = os.environ["HF_TOKEN"]                               # needs WRITE access if PUSH=1

# Load the base in bf16, NOT 4-bit (you can't cleanly merge into quantized weights)
if DEVICE == "cuda" and torch.cuda.is_available():
    free_gib = torch.cuda.mem_get_info()[0] // 2**30
    load_kwargs = dict(device_map="auto", max_memory={0: f"{max(free_gib - 1, 1)}GiB", "cpu": "24GiB"})
    print("CUDA:", torch.cuda.get_device_name(0), f"| free VRAM {free_gib} GiB")
else:
    load_kwargs = dict(device_map="cpu")
    print("merging on CPU")

base = AutoModelForCausalLM.from_pretrained(BASE_MODEL, dtype=torch.bfloat16, token=token, **load_kwargs)
model = PeftModel.from_pretrained(base, ADAPTER_REPO, subfolder=ADAPTER_SUBFOLDER, token=token)
merged = model.merge_and_unload()
merged.save_pretrained(OUT, safe_serialization=True, max_shard_size="4GB")
AutoTokenizer.from_pretrained(BASE_MODEL, token=token).save_pretrained(OUT)
print("saved to", OUT)

if PUSH:
    api = HfApi(token=token)
    api.create_repo(MERGED_REPO, private=True, exist_ok=True)
    api.upload_folder(folder_path=OUT, repo_id=MERGED_REPO, repo_type="model")   # weights + tokenizer + configs
    print("uploaded to", MERGED_REPO)
