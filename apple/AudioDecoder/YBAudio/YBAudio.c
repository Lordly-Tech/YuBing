#include "YBAudio.h"
#include <errno.h>
#include <stdio.h>
#include <libavformat/avformat.h>
#include <libavcodec/avcodec.h>
#include <libavcodec/codec_desc.h>
#include <libavutil/audio_fifo.h>
#include <libavutil/channel_layout.h>
#include <libswresample/swresample.h>

static void copy_tag(AVDictionary *metadata, const char *key, char *out, int capacity) {
    if (!out || capacity < 1) return;
    out[0] = 0;
    AVDictionaryEntry *item = av_dict_get(metadata, key, NULL, 0);
    if (item) snprintf(out, (size_t)capacity, "%s", item->value);
}

int yb_probe(const char *path, double *duration, char *title, int titleCapacity,
             char *artist, int artistCapacity, char *album, int albumCapacity) {
    AVFormatContext *format = NULL;
    int result = avformat_open_input(&format, path, NULL, NULL);
    if (result < 0) return result;
    result = avformat_find_stream_info(format, NULL);
    if (result >= 0) {
        if (duration) *duration = format->duration == AV_NOPTS_VALUE ? 0 :
            (double)format->duration / AV_TIME_BASE;
        const int audio = av_find_best_stream(format, AVMEDIA_TYPE_AUDIO, -1, -1, NULL, 0);
        if (audio >= 0) {
            av_dict_copy(&format->metadata, format->streams[audio]->metadata, AV_DICT_DONT_OVERWRITE);
        }
        copy_tag(format->metadata, "title", title, titleCapacity);
        copy_tag(format->metadata, "artist", artist, artistCapacity);
        copy_tag(format->metadata, "album", album, albumCapacity);
    }
    avformat_close_input(&format);
    return result;
}

int yb_probe_audio_info(const char *path, int *sampleRate, int *bitDepth,
                        int64_t *bitrate, int *isDSD, int *isLossless) {
    AVFormatContext *format = NULL;
    int result = avformat_open_input(&format, path, NULL, NULL);
    if (result < 0) return result;
    result = avformat_find_stream_info(format, NULL);
    if (result >= 0) {
        const int streamIndex = av_find_best_stream(
            format, AVMEDIA_TYPE_AUDIO, -1, -1, NULL, 0);
        if (streamIndex < 0) {
            result = streamIndex;
        } else {
            const AVStream *stream = format->streams[streamIndex];
            const AVCodecParameters *parameters = stream->codecpar;
            if (sampleRate) *sampleRate = parameters->sample_rate;
            if (bitDepth) *bitDepth = parameters->bits_per_raw_sample > 0
                ? parameters->bits_per_raw_sample
                : parameters->bits_per_coded_sample;
            if (bitrate) *bitrate = stream->codecpar->bit_rate > 0
                ? stream->codecpar->bit_rate : format->bit_rate;
            if (isDSD) *isDSD = parameters->codec_id == AV_CODEC_ID_DSD_LSBF
                || parameters->codec_id == AV_CODEC_ID_DSD_MSBF
                || parameters->codec_id == AV_CODEC_ID_DSD_LSBF_PLANAR
                || parameters->codec_id == AV_CODEC_ID_DSD_MSBF_PLANAR;
            const AVCodecDescriptor *descriptor = avcodec_descriptor_get(parameters->codec_id);
            if (isLossless) *isLossless = descriptor
                && (descriptor->props & AV_CODEC_PROP_LOSSLESS) != 0;
        }
    }
    avformat_close_input(&format);
    return result;
}

static int write_frame(AVFormatContext *output, AVCodecContext *encoder, AVFrame *frame) {
    int result = avcodec_send_frame(encoder, frame);
    if (result < 0) return result;
    AVPacket *packet = av_packet_alloc();
    if (!packet) return AVERROR(ENOMEM);
    while ((result = avcodec_receive_packet(encoder, packet)) >= 0) {
        av_packet_rescale_ts(packet, encoder->time_base, output->streams[0]->time_base);
        packet->stream_index = 0;
        result = av_interleaved_write_frame(output, packet);
        av_packet_unref(packet);
        if (result < 0) break;
    }
    av_packet_free(&packet);
    return result == AVERROR(EAGAIN) || result == AVERROR_EOF ? 0 : result;
}

static int encode_fifo(AVFormatContext *output, AVCodecContext *encoder,
                       AVAudioFifo *fifo, int final, int64_t *pts) {
    const int frameSize = encoder->frame_size > 0 ? encoder->frame_size : 4096;
    for (;;) {
        const int available = av_audio_fifo_size(fifo);
        if (available <= 0 || (available < frameSize && !final)) return 0;
        const int samples = available < frameSize ? available : frameSize;
        AVFrame *frame = av_frame_alloc();
        if (!frame) return AVERROR(ENOMEM);
        frame->format = encoder->sample_fmt;
        frame->sample_rate = encoder->sample_rate;
        frame->nb_samples = samples;
        frame->pts = *pts;
        int result = av_channel_layout_copy(&frame->ch_layout, &encoder->ch_layout);
        if (result >= 0) result = av_frame_get_buffer(frame, 0);
        if (result >= 0) {
            const int read = av_audio_fifo_read(fifo, (void **)frame->extended_data, samples);
            if (read != samples) result = AVERROR(EIO);
        }
        if (result >= 0) {
            *pts += samples;
            result = write_frame(output, encoder, frame);
        }
        av_frame_free(&frame);
        if (result < 0) return result;
    }
}

static int convert_frame(AVFormatContext *output, AVCodecContext *encoder,
                         AVAudioFifo *fifo, SwrContext *resampler,
                         AVCodecContext *decoder, AVFrame *decoded,
                         AVFrame *converted, int64_t *pts) {
    const int capacity = (int)av_rescale_rnd(
        swr_get_delay(resampler, decoder->sample_rate) + decoded->nb_samples,
        encoder->sample_rate, decoder->sample_rate, AV_ROUND_UP);
    if (capacity <= 0) return 0;
    av_frame_unref(converted);
    converted->format = encoder->sample_fmt;
    converted->sample_rate = encoder->sample_rate;
    converted->nb_samples = capacity;
    int result = av_channel_layout_copy(&converted->ch_layout, &encoder->ch_layout);
    if (result < 0) return result;
    result = av_frame_get_buffer(converted, 0);
    if (result < 0) return result;
    const int samples = swr_convert(resampler, converted->extended_data, capacity,
                                    (const uint8_t **)decoded->extended_data,
                                    decoded->nb_samples);
    if (samples < 0) return samples;
    if (samples == 0) return 0;
    if (av_audio_fifo_realloc(fifo, av_audio_fifo_size(fifo) + samples) < 0)
        return AVERROR(ENOMEM);
    const int written = av_audio_fifo_write(fifo, (void **)converted->extended_data, samples);
    if (written != samples) return AVERROR(EIO);
    return encode_fifo(output, encoder, fifo, 0, pts);
}

static int convert_audio(const char *input, const char *path, int watchAAC) {
    AVFormatContext *source = NULL, *output = NULL;
    AVCodecContext *decoder = NULL, *encoder = NULL;
    AVPacket *packet = NULL;
    AVFrame *decoded = NULL, *converted = NULL;
    AVAudioFifo *fifo = NULL;
    SwrContext *resampler = NULL;
    int result = avformat_open_input(&source, input, NULL, NULL);
    int streamIndex = -1;
    if (result < 0) goto done;
    result = avformat_find_stream_info(source, NULL);
    if (result < 0) goto done;
    streamIndex = av_find_best_stream(source, AVMEDIA_TYPE_AUDIO, -1, -1, NULL, 0);
    if (streamIndex < 0) { result = streamIndex; goto done; }
    const AVCodec *decoderCodec = avcodec_find_decoder(source->streams[streamIndex]->codecpar->codec_id);
    if (!decoderCodec) { result = AVERROR_DECODER_NOT_FOUND; goto done; }
    decoder = avcodec_alloc_context3(decoderCodec);
    if (!decoder) { result = AVERROR(ENOMEM); goto done; }
    result = avcodec_parameters_to_context(decoder, source->streams[streamIndex]->codecpar);
    if (result < 0) goto done;
    result = avcodec_open2(decoder, decoderCodec, NULL);
    if (result < 0) goto done;
    const AVCodec *encoderCodec = avcodec_find_encoder(watchAAC ? AV_CODEC_ID_AAC : AV_CODEC_ID_FLAC);
    if (!encoderCodec) { result = AVERROR_ENCODER_NOT_FOUND; goto done; }
    result = avformat_alloc_output_context2(&output, NULL, watchAAC ? "ipod" : "flac", path);
    if (result < 0 || !output) goto done;
    encoder = avcodec_alloc_context3(encoderCodec);
    if (!encoder) { result = AVERROR(ENOMEM); goto done; }
    encoder->sample_rate = watchAAC ? 48000 : decoder->sample_rate > 0
        ? (decoder->sample_rate > (watchAAC ? 48000 : 192000)
            ? (watchAAC ? 48000 : 192000) : decoder->sample_rate)
        : 44100;
    av_channel_layout_default(&encoder->ch_layout,
        decoder->ch_layout.nb_channels > 0
            ? (watchAAC && decoder->ch_layout.nb_channels > 2 ? 2 : decoder->ch_layout.nb_channels)
            : 2);
    const void *sampleFormats = NULL;
    result = avcodec_get_supported_config(encoder, encoderCodec,
        AV_CODEC_CONFIG_SAMPLE_FORMAT, 0, &sampleFormats, NULL);
    if (result < 0) goto done;
    encoder->sample_fmt = watchAAC ? AV_SAMPLE_FMT_FLTP : AV_SAMPLE_FMT_S32;
    if (sampleFormats && watchAAC) {
        const enum AVSampleFormat *formats = sampleFormats;
        int supportsFloatPlanar = 0;
        for (; *formats != AV_SAMPLE_FMT_NONE; ++formats) {
            if (*formats == AV_SAMPLE_FMT_FLTP) supportsFloatPlanar = 1;
        }
        if (!supportsFloatPlanar)
            encoder->sample_fmt = ((const enum AVSampleFormat *)sampleFormats)[0];
    } else if (sampleFormats) {
        const enum AVSampleFormat *formats = sampleFormats;
        int supportsS32 = 0;
        for (; *formats != AV_SAMPLE_FMT_NONE; ++formats) {
            if (*formats == AV_SAMPLE_FMT_S32) supportsS32 = 1;
        }
        if (!supportsS32)
            encoder->sample_fmt = ((const enum AVSampleFormat *)sampleFormats)[0];
    }
    encoder->time_base = (AVRational){1, encoder->sample_rate};
    if (watchAAC) {
        encoder->bit_rate = 256000;
        encoder->flags |= AV_CODEC_FLAG_GLOBAL_HEADER;
    }
    else encoder->compression_level = 5;
    result = avcodec_open2(encoder, encoderCodec, NULL);
    if (result < 0) goto done;
    AVStream *stream = avformat_new_stream(output, NULL);
    if (!stream) { result = AVERROR(ENOMEM); goto done; }
    stream->time_base = encoder->time_base;
    result = avcodec_parameters_from_context(stream->codecpar, encoder);
    if (result < 0) goto done;
    av_dict_copy(&output->metadata, source->metadata, 0);
    av_dict_copy(&output->metadata, source->streams[streamIndex]->metadata, AV_DICT_DONT_OVERWRITE);
    if (!(output->oformat->flags & AVFMT_NOFILE)) {
        result = avio_open(&output->pb, path, AVIO_FLAG_WRITE);
        if (result < 0) goto done;
    }
    result = avformat_write_header(output, NULL);
    if (result < 0) goto done;
    result = swr_alloc_set_opts2(&resampler, &encoder->ch_layout, encoder->sample_fmt,
        encoder->sample_rate, &decoder->ch_layout, decoder->sample_fmt,
        decoder->sample_rate, 0, NULL);
    if (result < 0 || !resampler) goto done;
    result = swr_init(resampler);
    if (result < 0) goto done;
    packet = av_packet_alloc(); decoded = av_frame_alloc(); converted = av_frame_alloc();
    if (!packet || !decoded || !converted) { result = AVERROR(ENOMEM); goto done; }
    const int fifoSize = encoder->frame_size > 0 ? encoder->frame_size : 4096;
    fifo = av_audio_fifo_alloc(encoder->sample_fmt, encoder->ch_layout.nb_channels, fifoSize);
    if (!fifo) { result = AVERROR(ENOMEM); goto done; }
    int64_t pts = 0;
    result = 0;
    while ((result = av_read_frame(source, packet)) >= 0) {
        if (packet->stream_index == streamIndex) {
            result = avcodec_send_packet(decoder, packet);
            if (result >= 0) {
                while ((result = avcodec_receive_frame(decoder, decoded)) >= 0) {
                    result = convert_frame(output, encoder, fifo, resampler,
                                           decoder, decoded, converted, &pts);
                    av_frame_unref(decoded);
                    if (result < 0) break;
                }
                if (result == AVERROR(EAGAIN) || result == AVERROR_EOF) result = 0;
            }
        } else result = 0;
        av_packet_unref(packet);
        if (result < 0) break;
    }
    if (result == AVERROR_EOF) result = 0;
    if (result < 0) goto done;
    result = avcodec_send_packet(decoder, NULL);
    if (result < 0 && result != AVERROR_EOF) goto done;
    while ((result = avcodec_receive_frame(decoder, decoded)) >= 0) {
        result = convert_frame(output, encoder, fifo, resampler,
                               decoder, decoded, converted, &pts);
        av_frame_unref(decoded);
        if (result < 0) break;
    }
    if (result == AVERROR_EOF || result == AVERROR(EAGAIN)) result = 0;
    if (result < 0) goto done;
    for (;;) {
        const int capacity = (int)av_rescale_rnd(
            swr_get_delay(resampler, decoder->sample_rate), encoder->sample_rate,
            decoder->sample_rate, AV_ROUND_UP);
        if (capacity <= 0) break;
        av_frame_unref(converted);
        converted->format = encoder->sample_fmt;
        converted->sample_rate = encoder->sample_rate;
        converted->nb_samples = capacity;
        result = av_channel_layout_copy(&converted->ch_layout, &encoder->ch_layout);
        if (result < 0) goto done;
        result = av_frame_get_buffer(converted, 0);
        if (result < 0) goto done;
        const int samples = swr_convert(resampler, converted->extended_data, capacity, NULL, 0);
        if (samples < 0) { result = samples; goto done; }
        if (samples == 0) break;
        if (av_audio_fifo_realloc(fifo, av_audio_fifo_size(fifo) + samples) < 0) {
            result = AVERROR(ENOMEM); goto done;
        }
        const int written = av_audio_fifo_write(fifo, (void **)converted->extended_data, samples);
        if (written != samples) { result = AVERROR(EIO); goto done; }
        result = encode_fifo(output, encoder, fifo, 0, &pts);
        if (result < 0) goto done;
    }
    result = encode_fifo(output, encoder, fifo, 1, &pts);
    if (result < 0) goto done;
    result = write_frame(output, encoder, NULL);
    if (result >= 0) result = av_write_trailer(output);
done:
    if (result < 0) remove(path);
    av_frame_free(&converted); av_frame_free(&decoded); av_packet_free(&packet);
    av_audio_fifo_free(fifo);
    swr_free(&resampler); avcodec_free_context(&decoder); avcodec_free_context(&encoder);
    if (output && !(output->oformat->flags & AVFMT_NOFILE) && output->pb) avio_closep(&output->pb);
    avformat_free_context(output); avformat_close_input(&source);
    return result;
}

int yb_convert(const char *input, const char *path, const char *cover, const char *lyrics) {
    (void)cover; (void)lyrics;
    return convert_audio(input, path, 0);
}

int yb_convert_for_watch(const char *input, const char *path) {
    return convert_audio(input, path, 1);
}
