# BeatNet model notice

YuBing includes a Core ML conversion of the generic BeatNet model by Mojtaba
Heydari. The conversion is retained from the upstream MeloX implementation.

- Source: https://github.com/mjhydri/BeatNet
- Paper: “BeatNet: CRNN and Particle Filtering for Online Joint Beat,
  Downbeat, Tempo and Meter Tracking”
- Original model license: Creative Commons Attribution 4.0 International
  (CC BY 4.0)
- Changes: the PyTorch network was exported as a fixed 32-second Core ML
  ML Program with FP16 compute precision. The model returns beat and downbeat
  activation probabilities. Feature extraction and temporal decoding run in
  YuBing.

The full license text is available at:
https://creativecommons.org/licenses/by/4.0/legalcode
