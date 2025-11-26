#include "audio_plugin.h"
#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>
#include <windows.h>
#include <functiondiscoverykeys_devpkey.h>
#include <iostream>

// Include the BinaryMessengerImpl header
#include "../flutter/ephemeral/cpp_client_wrapper/binary_messenger_impl.h"

// C-style registration function
void AudioPluginRegisterWithRegistrar(FlutterDesktopPluginRegistrarRef registrar_ref) {
    AudioPlugin::RegisterWithRegistrar(registrar_ref);
}

void AudioPlugin::RegisterWithRegistrar(FlutterDesktopPluginRegistrarRef registrar_ref) {
    // Create plugin instance (will be kept alive as static)
    static auto plugin = std::make_unique<AudioPlugin>();

    // Get the binary messenger using the C++ wrapper
    FlutterDesktopMessengerRef messenger_ref = FlutterDesktopPluginRegistrarGetMessenger(registrar_ref);
    static flutter::BinaryMessengerImpl messenger(messenger_ref);

    // Create method channel
    auto method_channel = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
        &messenger, "com.phone_audio_speaker/audio",
        &flutter::StandardMethodCodec::GetInstance());

    method_channel->SetMethodCallHandler(
        [plugin_ptr = plugin.get()](const auto& call, auto result) {
            plugin_ptr->HandleMethodCall(call, std::move(result));
        });

    plugin->channel_ = std::move(method_channel);

    // Setup event channel for audio streaming
    auto event_channel = std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
        &messenger, "com.phone_audio_speaker/audio_events",
        &flutter::StandardMethodCodec::GetInstance());

    auto event_handler = std::make_unique<flutter::StreamHandlerFunctions<flutter::EncodableValue>>(
        [plugin_ptr = plugin.get()](
            const flutter::EncodableValue* arguments,
            std::unique_ptr<flutter::EventSink<flutter::EncodableValue>>&& events)
            -> std::unique_ptr<flutter::StreamHandlerError<flutter::EncodableValue>> {
            plugin_ptr->event_sink_ = std::move(events);
            return nullptr;
        },
        [plugin_ptr = plugin.get()](const flutter::EncodableValue* arguments)
            -> std::unique_ptr<flutter::StreamHandlerError<flutter::EncodableValue>> {
            plugin_ptr->event_sink_ = nullptr;
            return nullptr;
        });

    event_channel->SetStreamHandler(std::move(event_handler));
    plugin->event_channel_ = std::move(event_channel);
}

AudioPlugin::AudioPlugin() : is_capturing_(false) {
    CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
}

AudioPlugin::~AudioPlugin() {
    Dispose();
    CoUninitialize();
}

void AudioPlugin::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& method_call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {

    const auto& method_name = method_call.method_name();

    if (method_name == "initialize") {
        bool success = Initialize();
        result->Success(flutter::EncodableValue(success));
    }
    else if (method_name == "startCapture") {
        const auto* arguments = std::get_if<flutter::EncodableMap>(method_call.arguments());
        if (arguments) {
            int sample_rate = 48000;
            int buffer_size = 1024;

            auto sample_rate_it = arguments->find(flutter::EncodableValue("sampleRate"));
            if (sample_rate_it != arguments->end()) {
                sample_rate = std::get<int>(sample_rate_it->second);
            }

            auto buffer_size_it = arguments->find(flutter::EncodableValue("bufferSize"));
            if (buffer_size_it != arguments->end()) {
                buffer_size = std::get<int>(buffer_size_it->second);
            }

            bool success = StartCapture(sample_rate, buffer_size);
            result->Success(flutter::EncodableValue(success));
        } else {
            result->Error("INVALID_ARGUMENT", "Arguments must be a map");
        }
    }
    else if (method_name == "stopCapture") {
        bool success = StopCapture();
        result->Success(flutter::EncodableValue(success));
    }
    else if (method_name == "getLatency") {
        int latency = GetLatency();
        result->Success(flutter::EncodableValue(latency));
    }
    else if (method_name == "dispose") {
        Dispose();
        result->Success();
    }
    else {
        result->NotImplemented();
    }
}

bool AudioPlugin::Initialize() {
    HRESULT hr;

    hr = CoCreateInstance(
        __uuidof(MMDeviceEnumerator),
        nullptr,
        CLSCTX_ALL,
        __uuidof(IMMDeviceEnumerator),
        (void**)&device_enumerator_);

    if (FAILED(hr)) {
        std::cerr << "Failed to create device enumerator" << std::endl;
        return false;
    }

    return true;
}

bool AudioPlugin::StartCapture(int sample_rate, int buffer_size) {
    if (is_capturing_) {
        return false;
    }

    sample_rate_ = sample_rate;
    buffer_size_ = buffer_size;

    HRESULT hr;

    // Get default audio endpoint (speakers/output)
    hr = device_enumerator_->GetDefaultAudioEndpoint(
        eRender,  // Use eRender to capture what's playing
        eConsole,
        &audio_device_);

    if (FAILED(hr)) {
        std::cerr << "Failed to get default audio endpoint" << std::endl;
        return false;
    }

    // Activate audio client
    hr = audio_device_->Activate(
        __uuidof(IAudioClient),
        CLSCTX_ALL,
        nullptr,
        (void**)&audio_client_);

    if (FAILED(hr)) {
        std::cerr << "Failed to activate audio client" << std::endl;
        return false;
    }

    // Define our desired format: 16-bit PCM, stereo, 48kHz
    WAVEFORMATEX wave_format = {};
    wave_format.wFormatTag = WAVE_FORMAT_PCM;
    wave_format.nChannels = 2;  // Stereo
    wave_format.nSamplesPerSec = sample_rate_;  // 48000 Hz
    wave_format.wBitsPerSample = 16;  // 16-bit
    wave_format.nBlockAlign = wave_format.nChannels * wave_format.wBitsPerSample / 8;
    wave_format.nAvgBytesPerSec = wave_format.nSamplesPerSec * wave_format.nBlockAlign;
    wave_format.cbSize = 0;

    // Get the mix format to see what the system uses
    WAVEFORMATEX* mix_format = nullptr;
    hr = audio_client_->GetMixFormat(&mix_format);

    if (FAILED(hr)) {
        std::cerr << "Failed to get mix format" << std::endl;
        return false;
    }

    // Initialize audio client in loopback mode to capture system audio
    // We must use the system's mix format for loopback mode
    REFERENCE_TIME requested_duration = 10000000;  // 1 second

    hr = audio_client_->Initialize(
        AUDCLNT_SHAREMODE_SHARED,
        AUDCLNT_STREAMFLAGS_LOOPBACK,  // Loopback to capture system audio
        requested_duration,
        0,
        mix_format,
        nullptr);

    // Store the actual format we're capturing
    capture_channels_ = mix_format->nChannels;
    capture_sample_rate_ = mix_format->nSamplesPerSec;

    // Check if it's float format (WAVE_FORMAT_EXTENSIBLE or WAVE_FORMAT_IEEE_FLOAT)
    if (mix_format->wFormatTag == WAVE_FORMAT_IEEE_FLOAT ||
        (mix_format->wFormatTag == WAVE_FORMAT_EXTENSIBLE && mix_format->wBitsPerSample == 32)) {
        is_float_format_ = true;
        capture_bits_per_sample_ = 32;
    } else {
        is_float_format_ = false;
        capture_bits_per_sample_ = mix_format->wBitsPerSample;
    }

    CoTaskMemFree(mix_format);

    if (FAILED(hr)) {
        std::cerr << "Failed to initialize audio client" << std::endl;
        return false;
    }

    std::cout << "Audio format: " << capture_channels_ << " channels, "
              << capture_sample_rate_ << " Hz, " << capture_bits_per_sample_ << " bits"
              << (is_float_format_ ? " (float)" : " (PCM)") << std::endl;

    // Get the capture client
    hr = audio_client_->GetService(
        __uuidof(IAudioCaptureClient),
        (void**)&capture_client_);

    if (FAILED(hr)) {
        std::cerr << "Failed to get capture client" << std::endl;
        return false;
    }

    // Start audio capture
    hr = audio_client_->Start();
    if (FAILED(hr)) {
        std::cerr << "Failed to start audio client" << std::endl;
        return false;
    }

    is_capturing_ = true;
    start_time_ = GetTickCount();

    // Start capture thread
    capture_thread_ = std::thread(&AudioPlugin::CaptureThreadFunc, this);

    return true;
}

bool AudioPlugin::StopCapture() {
    if (!is_capturing_) {
        return false;
    }

    is_capturing_ = false;

    // Wait for capture thread to finish
    if (capture_thread_.joinable()) {
        capture_thread_.join();
    }

    // Stop and clean up
    if (audio_client_) {
        audio_client_->Stop();
    }

    if (capture_client_) {
        capture_client_->Release();
        capture_client_ = nullptr;
    }

    if (audio_client_) {
        audio_client_->Release();
        audio_client_ = nullptr;
    }

    if (audio_device_) {
        audio_device_->Release();
        audio_device_ = nullptr;
    }

    return true;
}

void AudioPlugin::CaptureThreadFunc() {
    // Set thread priority for real-time audio
    DWORD task_index = 0;
    HANDLE task_handle = AvSetMmThreadCharacteristics(TEXT("Pro Audio"), &task_index);

    // Buffer to accumulate audio data before sending
    std::vector<uint8_t> accumulated_buffer;
    const size_t target_buffer_size = 4096; // Send in 4KB chunks for better network efficiency

    while (is_capturing_) {
        Sleep(5);  // Reduced sleep time for more responsive capture

        UINT32 packet_length = 0;
        HRESULT hr = capture_client_->GetNextPacketSize(&packet_length);

        while (packet_length != 0 && is_capturing_) {
            BYTE* data = nullptr;
            UINT32 frames_available = 0;
            DWORD flags = 0;

            hr = capture_client_->GetBuffer(
                &data,
                &frames_available,
                &flags,
                nullptr,
                nullptr);

            if (FAILED(hr)) {
                break;
            }

            // If silence flag is set, we can skip or zero out the buffer
            if (flags & AUDCLNT_BUFFERFLAGS_SILENT) {
                data = nullptr;
            }

            if (data != nullptr && frames_available > 0) {
                // Calculate actual buffer size based on format
                UINT32 bytes_per_frame = capture_channels_ * (capture_bits_per_sample_ / 8);
                UINT32 buffer_size = frames_available * bytes_per_frame;

                // Convert float to 16-bit PCM if needed
                std::vector<uint8_t> audio_buffer;

                if (is_float_format_) {
                    // Convert 32-bit float to 16-bit PCM
                    UINT32 output_size = frames_available * capture_channels_ * 2; // 2 bytes per 16-bit sample
                    audio_buffer.resize(output_size);

                    float* float_data = reinterpret_cast<float*>(data);
                    int16_t* output_data = reinterpret_cast<int16_t*>(audio_buffer.data());

                    for (UINT32 i = 0; i < frames_available * capture_channels_; i++) {
                        float sample = float_data[i];
                        // Clamp to [-1.0, 1.0]
                        if (sample > 1.0f) sample = 1.0f;
                        if (sample < -1.0f) sample = -1.0f;
                        // Convert to 16-bit
                        output_data[i] = static_cast<int16_t>(sample * 32767.0f);
                    }
                } else {
                    // Already PCM, just copy
                    audio_buffer.assign(data, data + buffer_size);
                }

                // Accumulate audio data
                if (!audio_buffer.empty()) {
                    accumulated_buffer.insert(accumulated_buffer.end(),
                                            audio_buffer.begin(),
                                            audio_buffer.end());
                }
            }

            hr = capture_client_->ReleaseBuffer(frames_available);
            if (FAILED(hr)) {
                break;
            }

            hr = capture_client_->GetNextPacketSize(&packet_length);
        }

        // Send accumulated buffer when it reaches target size
        if (accumulated_buffer.size() >= target_buffer_size && event_sink_) {
            event_sink_->Success(flutter::EncodableValue(accumulated_buffer));
            accumulated_buffer.clear();
        }
    }

    // Send any remaining data
    if (!accumulated_buffer.empty() && event_sink_) {
        event_sink_->Success(flutter::EncodableValue(accumulated_buffer));
    }

    if (task_handle) {
        AvRevertMmThreadCharacteristics(task_handle);
    }
}

int AudioPlugin::GetLatency() {
    if (audio_client_ && is_capturing_) {
        REFERENCE_TIME latency;
        HRESULT hr = audio_client_->GetStreamLatency(&latency);
        if (SUCCEEDED(hr)) {
            // Convert from 100-nanosecond units to milliseconds
            return static_cast<int>(latency / 10000);
        }
    }
    return 0;
}

void AudioPlugin::Dispose() {
    StopCapture();

    if (device_enumerator_) {
        device_enumerator_->Release();
        device_enumerator_ = nullptr;
    }
}
