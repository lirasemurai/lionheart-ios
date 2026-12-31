#pragma once
#include <stdint.h>
/* Positive pressed bits here, converted to active-low at the P1 boundary. */
enum {
    SelectBit=1, L3Bit=2, R3Bit=4, StartBit=8, UpBit=16, RightBit=32, DownBit=64, LeftBit=128,
    L2Bit=256, R2Bit=512, L1Bit=1024, R1Bit=2048, TriangleBit=4096, CircleBit=8192,
    CrossBit=16384, SquareBit=32768
};
static inline uint16_t mobile_direction(float x, float y) {
    return (x < -0.36f ? LeftBit : x > 0.36f ? RightBit : 0) |
           (y < -0.36f ? UpBit : y > 0.36f ? DownBit : 0);
}
static inline uint16_t mobile_word(uint16_t touch, uint16_t controller, int blocked) {
    return blocked ? UINT16_MAX : (uint16_t)~(touch | controller);
}
#ifdef __cplusplus
extern "C" {
#endif
uint16_t mobile_buttons(void);
int mobile_tick(void *window, int currentDisc, int count);
void mobile_result(int ok);
#ifdef __cplusplus
}
#endif
void mobile_presented(void);
