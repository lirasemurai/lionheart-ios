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
int mobile_speed(void);
int mobile_no_encounters(void);
unsigned mobile_inserted_disc(void);
int mobile_auto_disc(void);
int mobile_analog(void);
void mobile_axes(uint8_t *axes);
void mobile_rumble(unsigned small, unsigned large);
uint16_t mobile_buttons(void);
int mobile_tick(void *window, int currentDisc, int count);
void mobile_result(int ok);
#ifdef __cplusplus
}
#endif
void mobile_presented(void);

static inline uint8_t mobile_axis(float v, float dz) {
    if (v >= 1) return 255;
    if (v <= -1) return 0;
    if (v > dz) return 128 + (int)(127*(v-dz)/(1-dz)+0.5f);
    if (v < -dz) return 128 - (int)(128*(-v-dz)/(1-dz)+0.5f);
    return 128;
}
static inline unsigned mobile_disc_request(unsigned prompt, unsigned expected, unsigned current,
                                         unsigned count, unsigned *ticks) {
    if (!prompt || !expected || expected>4 || expected>count || expected==current) {
        *ticks=0;
        return 0;
    }
    if (*ticks>=12) return 0;
    return ++*ticks==12 ? expected : 0;
}
