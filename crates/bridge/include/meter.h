#ifndef METER_BRIDGE_H
#define METER_BRIDGE_H
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

uint32_t meter_api_version(void);
char *meter_request(const uint8_t *bytes, size_t len);
void meter_release(char *data);

#ifdef __cplusplus
}
#endif
#endif
