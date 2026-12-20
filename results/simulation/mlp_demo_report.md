| Metric | Value |
|---|---|
| Hidden layer (INT8) vs NumPy golden | match |
| Logits (INT32) vs NumPy golden | match |
| Classes vs NumPy golden | match |
| Accelerated inference (CPU + accelerator) | 1226 cycles |
| Accelerator busy, layer 1 / layer 2 | 88 / 136 cycles |
| Software-only inference on RV32I | 179582 cycles |
| Speed-up | 146.5x |
| Predicted classes | [2, 2, 1, 2, 2, 2, 2, 2] |
