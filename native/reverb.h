#ifndef ANYMUSIC_REVERB_H_
#define ANYMUSIC_REVERB_H_

#include <algorithm>
#include <cmath>
#include <cstddef>
#include <vector>

// Réverbération commune à Windows et Android (réseau de Schroeder-Moorer :
// huit peignes amortis puis quatre passe-tout par oreille), appliquée sur
// place à du son entrelacé.
class Reverb {
 public:
  void Prepare(int rate) {
    const double scale = rate / 44100.0;
    auto resize = [scale](Line& line, int length) {
      line.data.assign(std::max(1, static_cast<int>(length * scale)), 0.0f);
      line.at = 0;
      line.low = 0;
    };
    resize(before_, 882);  // 20 ms avant la première réflexion
    for (int ear = 0; ear < 2; ++ear) {
      for (int i = 0; i < 8; ++i) {
        resize(combs_[ear][i], kCombs[i] + ear * kSpread);
      }
      for (int i = 0; i < 4; ++i) {
        resize(passes_[ear][i], kPasses[i] + ear * kSpread);
      }
    }
    for (float& v : cut_) v = 0;
    cut_amount_ = 1.0f - std::exp(-6.2831853f * kLowCut / rate);
    level_ = 0;
    smoothing_ = 1.0f - std::exp(-1.0f / (0.05f * rate));
    tail_length_ = rate * 4;
    tail_ = 0;
  }

  // [level] : 0 (éteinte) à 1. Le dosage glisse, sans claquement.
  void Process(float* left, float* right, int stride, int frames,
               float level) {
    if (level > 0) tail_ = tail_length_;
    if (tail_ <= 0 || before_.data.empty()) return;
    for (int n = 0; n < frames; ++n) {
      level_ += (level - level_) * smoothing_;
      float& l = left[n * stride];
      float& r = right ? right[n * stride] : l;
      const float in = before_.data[before_.at];
      // Les peignes additionnent le grave en phase : sans cette coupe, la
      // salle gronde.
      float v = (l + r) * 0.015f;
      for (float& low : cut_) {
        low += (v - low) * cut_amount_;
        v -= low;
      }
      // Valeur inaudible : évite les nombres infimes, très lents à calculer.
      before_.data[before_.at] = v + 1e-15f;
      if (++before_.at == before_.data.size()) before_.at = 0;
      float wet[2];
      for (int ear = 0; ear < 2; ++ear) {
        float sum = 0;
        for (Line& comb : combs_[ear]) {
          float& cell = comb.data[comb.at];
          const float out = cell;
          comb.low = out * (1 - kDamping) + comb.low * kDamping;
          cell = in + comb.low * kFeedback;
          if (++comb.at == comb.data.size()) comb.at = 0;
          sum += out;
        }
        for (Line& pass : passes_[ear]) {
          float& cell = pass.data[pass.at];
          const float out = cell - sum;
          cell = sum + cell * 0.5f;
          if (++pass.at == pass.data.size()) pass.at = 0;
          sum = out;
        }
        wet[ear] = sum;
      }
      const float dry = 1 - 0.25f * level_;
      const float gain = kWet * level_;
      l = Soften(l * dry + wet[0] * gain);
      if (right) r = Soften(r * dry + wet[1] * gain);
    }
    tail_ -= frames;
  }

  // Son en nombres entiers ; [full] : valeur du plein volume.
  template <typename T>
  void ProcessIntegers(T* data, int channels, int frames, float level,
                       float full) {
    const int used = std::min(channels, 2);
    scratch_.resize(static_cast<size_t>(frames) * 2);
    for (int n = 0; n < frames; ++n) {
      for (int c = 0; c < used; ++c) {
        scratch_[n * 2 + c] = data[n * channels + c] / full;
      }
    }
    Process(scratch_.data(), used == 2 ? scratch_.data() + 1 : nullptr, 2,
            frames, level);
    for (int n = 0; n < frames; ++n) {
      for (int c = 0; c < used; ++c) {
        // 0,9999 : la valeur reste représentable une fois arrondie.
        const float v =
            std::min(std::max(scratch_[n * 2 + c], -1.0f), 0.9999f);
        data[n * channels + c] = static_cast<T>(v * full);
      }
    }
  }

 private:
  struct Line {
    std::vector<float> data;
    size_t at = 0;
    float low = 0;
  };

  // Longueurs des lignes à 44,1 kHz, premières entre elles ou presque : les
  // échos ne se superposent pas.
  static constexpr int kCombs[8] = {1116, 1188, 1277, 1356,
                                    1422, 1491, 1557, 1617};
  static constexpr int kPasses[4] = {556, 441, 341, 225};
  static constexpr int kSpread = 23;
  static constexpr float kFeedback = 0.88f;
  static constexpr float kDamping = 0.35f;
  static constexpr float kLowCut = 260.0f;  // Hz, trois étages
  static constexpr float kWet = 2.0f;

  // Au-delà de 90 %, arrondi en douceur : jamais de saturation.
  static float Soften(float v) {
    const float size = std::fabs(v);
    if (size <= 0.9f) return v;
    return std::copysign(0.9f + 0.1f * std::tanh((size - 0.9f) * 10), v);
  }

  Line before_;
  Line combs_[2][8];
  Line passes_[2][4];
  float cut_[3] = {0, 0, 0};
  float cut_amount_ = 0;
  float level_ = 0;
  float smoothing_ = 0;
  // Échantillons à traiter encore pour laisser mourir la queue.
  int tail_ = 0;
  int tail_length_ = 0;
  std::vector<float> scratch_;
};

#endif  // ANYMUSIC_REVERB_H_
