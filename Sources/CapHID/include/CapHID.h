#pragma once
#include <stdbool.h>
#include <stdint.h>

uint32_t cap_open_keyboard(void);
bool cap_read_caps_lock(uint32_t connection, bool *enabled);
bool cap_write_caps_lock(uint32_t connection, bool enabled);
void cap_close_keyboard(uint32_t connection);
