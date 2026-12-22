#ifndef CRC_H
#define CRC_H

#include <stdint.h>

extern uint32_t Crc32(uint32_t const initialCrc, uint8_t const bytes[],
                      uint32_t const len);

#endif // CRC_H
