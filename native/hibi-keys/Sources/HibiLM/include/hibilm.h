#ifndef HIBILM_H
#define HIBILM_H
#include <stdint.h>
#if !defined(__clang__)
#define _Nullable
#define _Nonnull
#endif
/// 次の1字の当てやすさを出す、小さな言語モデル。重みはファイルのまま読む（mmap）ので、使うメモリは途中の計算のぶんだけ
typedef struct HibiLM HibiLM;
/// 読めなければ NULL
HibiLM *_Nullable hlm_open(const char *_Nonnull path);
void hlm_close(HibiLM *_Nullable m);
/// 根（文のはじめ）
#define HLM_ROOT 0
/// node のあとに字 cp が来たところ。lp にその対数確率。もう場所がなければ -1
int32_t hlm_step(HibiLM *_Nonnull m, int32_t node, uint32_t cp, float *_Nonnull lp);
/// 計算した字の数（覚えている分）と、覚えたことの捨てかた
int32_t hlm_used(const HibiLM *_Nonnull m);
/// これまでに計算した字の数
int32_t hlm_count(const HibiLM *_Nonnull m);
int32_t hlm_room(const HibiLM *_Nonnull m);
void hlm_clear(HibiLM *_Nonnull m);
#endif
