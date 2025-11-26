#ifndef AUDIO_PLUGIN_H_
#define AUDIO_PLUGIN_H_

#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>
#include <flutter/event_channel.h>
#include <flutter/event_stream_handler_functions.h>

#include <windows.h>
#include <mmdeviceapi.h>
#include <audioclient.h>
#include <avrt.h>
#include <memory>
#include <thread>
#include <atomic>
#include <vector>

// C-style registration function
void AudioPluginRegisterWithRegistrar(FlutterDesktopPluginRegistrarRef registrar);

class AudioPlugin {
public:
    static void RegisterWithRegistrar(FlutterDesktopPluginRegistrarRef registrar);

    AudioPlugin();
    virtual ~AudioPlugin();

private:
    void HandleMethodCall(
        const flutter::MethodCall<flutter::EncodableValue>& method_call,
        std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

    bool Initialize();
    bool StartCapture(int sample_rate, int buffer_size);
    bool StopCapture();
    int GetLatency();
    void Dispose();

    void CaptureThreadFunc();

    std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
    std::unique_ptr<flutter::EventChannel<flutter::EncodableValue>> event_channel_;
    std::unique_ptr<flutter::EventSink<flutter::EncodableValue>> event_sink_;

    // WASAPI components
    IMMDeviceEnumerator* device_enumerator_ = nullptr;
    IMMDevice* audio_device_ = nullptr;
    IAudioClient* audio_client_ = nullptr;
    IAudioCaptureClient* capture_client_ = nullptr;

    std::thread capture_thread_;
    std::atomic<bool> is_capturing_;
    int sample_rate_ = 48000;
    int buffer_size_ = 1024;
    DWORD start_time_ = 0;

    // Audio format info
    int capture_channels_ = 2;
    int capture_sample_rate_ = 48000;
    int capture_bits_per_sample_ = 16;
    bool is_float_format_ = false;
};

#endif  // AUDIO_PLUGIN_H_
