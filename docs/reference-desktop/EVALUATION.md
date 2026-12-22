# PocketLedger AI v2 — Receipt ML Evaluation Report (`M0` vs `M2`)

## 1. Environment & Artifact Summary

- **Dataset:** `amohseni/receipt_VLM_information_extraction` (`train = 870`, `test = 97`, quarantined `9`)
- **Merchant-Disjoint Split:** `train_ft = 773`, `val_ft = 89`, `hf_test = 96`, `hf_test_dedup = 62`
- **Leakage Audit (`train` vs `test`):** `sha256 = 3`, `pHash = 33`, `purchase_key = 4`, `campus_ood_sha256 = 0`
- **Fine-Tuned Model:** `models/receipt_hybrid_v2.onnx` (`103.7 KB`, parity max diff `3.8e-06`, seed `2026`)
- **Calibration (on `val_ft`):** `T_row = 2.2`, `T_cand = 2.75`, `cand_threshold = 0.725`
- **Hardware:** `Windows-11-10.0.26200-SP0` · `16` logical CPUs · Peak RSS `476.3 MB`
- **End-to-End Warm CPU Latency (`M2`, n=10):** `p50 = 4.31 s` (`4306.1 ms`), `p95 = 9.04 s` (`9043.0 ms`)
- **Privacy Note:** Private `campus_ood` images remain local and gitignored; only redacted counts and metrics appear below.

## 2. Head-to-Head Model Comparison (`M0` Baseline vs `M2` Fine-Tuned Hybrid ONNX)

| Model | Split | n | `total_sen` P / R / F1 (0-sen) | `date` F1 | `company` ANLS / F1 / CER | `address` ANLS | Ledger Macro-F1 | Micro-F1 | Joint Acc | `items[]` F1 (`≥0.80`) | `ECE` |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `M0` RapidOCR + Rules | `hf_test` | 96 | 75.0% / 53.1% / **62.2%** | 87.9% | 84.9% / 75.4% / 14.7% | 72.0% | **75.2%** | 75.6% | 27.1% | N/A | 0.0213 |
| **`M2` Hybrid ONNX** | `hf_test` | 96 | 91.5% / 89.6% / **90.5%** | 92.9% | 87.3% / 77.1% / 13.1% | 87.7% | **86.8%** | 86.7% | 59.4% | N/A | 0.0809 |
| `M0` RapidOCR + Rules | `hf_test_dedup` | 62 | 84.4% / 61.3% / **71.0%** | 84.5% | 80.9% / 69.9% / 18.2% | 77.5% | **75.1%** | 75.1% | 29.0% | N/A | 0.0903 |
| **`M2` Hybrid ONNX** | `hf_test_dedup` | 62 | 91.8% / 90.3% / **91.1%** | 90.6% | 84.6% / 72.6% / 15.7% | 89.2% | **84.8%** | 84.6% | 53.2% | N/A | 0.0727 |
| `M0` RapidOCR + Rules | `campus_ood` | 19 | 82.3% / 73.7% / **77.8%** | 97.3% | 86.7% / 73.7% / 13.2% | N/A | **82.9%** | 82.9% | 47.4% | 70.4% | 0.0926 |
| **`M2` Hybrid ONNX** | `campus_ood` | 19 | 84.2% / 84.2% / **84.2%** | 100.0% | 81.5% / 68.4% / 16.2% | N/A | **84.2%** | 84.2% | 52.6% | 71.6% | 0.2878 |

## 3. Exact Confusion Counts (`TP / FP / FN / TN`) on `hf_test`

| Model | Field | TP | FP | FN | TN | Precision | Recall | F1 | Exact Acc |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `M0` | `company_name` | 72 | 23 | 24 | 0 | 0.7579 | 0.7500 | 0.7539 | 0.5833 |
| `M0` | `date` | 80 | 6 | 16 | 0 | 0.9302 | 0.8333 | 0.8791 | 0.8333 |
| `M0` | `address` | 57 | 27 | 39 | 0 | 0.6786 | 0.5938 | 0.6333 | 0.0000 |
| `M0` | `total_sen` | 51 | 17 | 45 | 0 | 0.7500 | 0.5312 | 0.6220 | 0.5312 |
| **`M2`** | `company_name` | 74 | 22 | 22 | 0 | 0.7708 | 0.7708 | 0.7708 | 0.6042 |
| **`M2`** | `date` | 85 | 2 | 11 | 0 | 0.9770 | 0.8854 | 0.9290 | 0.8854 |
| **`M2`** | `address` | 82 | 14 | 14 | 0 | 0.8542 | 0.8542 | 0.8542 | 0.0000 |
| **`M2`** | `total_sen` | 86 | 8 | 10 | 0 | 0.9149 | 0.8958 | 0.9053 | 0.8958 |

## 4. Promotion Gate Verification (Design v4 §6)

| Gate | Result | Detail |
| --- | --- | --- |
| hf_test Ledger-Critical Macro-F1 improves over M0 | PASS | M2=0.8684 vs M0=0.7517 |
| hf_test total_sen 0-sen F1 improves or matches M0 | PASS | M2=0.9053 vs M0=0.6220 |
| Offline warm CPU latency p50 <= 5.0s | PASS | p50=4.31s, p95=9.04s |
| Peak process RSS <= 1024 MB | PASS | 476.3 MB |
| Quantized/exported ONNX artifact <= 300 MB | PASS | 103.7 KB |
| campus_ood Ledger-Critical Macro-F1 >= M0 | PASS | M2=0.8421 vs M0=0.8292 |
| campus_ood items[] F1 non-regression (>= M0) | PASS | M2=0.7160 vs M0=0.7037 |

- **Overall Promotion Status:** **`PASSED`**
- **Exact Byte Duplicate Detection (`campus_ood`, 20 files / 19 unique):** `TP=1`, `FP=0`, `FN=0`
- **Human-in-the-Loop Safety:** Every scanned receipt remains `status = 'draft'` with `review_required = True` regardless of model confidence.
