#ifndef EKO_FFI_H
#define EKO_FFI_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct EkoEngineHandle EkoEngineHandle;

EkoEngineHandle *eko_engine_new(void);
void eko_engine_free(EkoEngineHandle *handle);

char *eko_engine_play_file(EkoEngineHandle *handle, const char *path);
char *eko_engine_play_url(EkoEngineHandle *handle, const char *url);
void eko_engine_pause(EkoEngineHandle *handle);
void eko_engine_resume(EkoEngineHandle *handle);
void eko_engine_stop(EkoEngineHandle *handle);
void eko_engine_seek(EkoEngineHandle *handle, double secs);
void eko_engine_set_volume(EkoEngineHandle *handle, double vol);
void eko_engine_set_device(EkoEngineHandle *handle, const char *name);
void eko_engine_set_eq(EkoEngineHandle *handle, bool enabled, double preamp, const float *gains_ptr, size_t gains_len);
void eko_engine_set_eq_mode(EkoEngineHandle *handle, int32_t mode);
void eko_engine_set_replaygain(EkoEngineHandle *handle, bool has_gain, float gain_db);

char *eko_engine_status_json(EkoEngineHandle *handle);
char *eko_engine_bands_json(EkoEngineHandle *handle);
char *eko_signal_path_json(const char *input_json);
char *eko_list_devices_json(void);
char *eko_scan_music_folder_json(const char *path);
char *eko_read_metadata_json(const char *path);
char *eko_read_cover_data_uri(const char *path);
int32_t eko_write_tags(const char *path, const char *title, const char *artist, const char *album);

void eko_string_free(char *ptr);

#ifdef __cplusplus
}
#endif

#endif /* EKO_FFI_H */
