#ifndef STOCKFISH_KIT_BRIDGE_H
#define STOCKFISH_KIT_BRIDGE_H

#ifdef __cplusplus
extern "C" {
#endif

// One UCI runtime per process. Returns 1 on success, -1 on failure.
int sf_start(void);
int sf_send(const char *command);
// Blocking read: includes '\n'; long lines arrive in chunks. 0 = EOF, -1 = error.
int sf_read_line(char *buffer, int capacity);

#ifdef __cplusplus
}
#endif

#endif
