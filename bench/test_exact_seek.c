/*
 * SPDX-License-Identifier: LGPL-2.1-or-later
 * This file is part of FFmpeg.
 *
 * FFmpeg is free software; you can redistribute it and/or
 * modify it under the terms of the GNU Lesser General Public
 * License as published by the Free Software Foundation; either
 * version 2.1 of the License, or (at your option) any later version.
 *
 * FFmpeg is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
 * Lesser General Public License for more details.
 *
 * You should have received a copy of the GNU Lesser General Public
 * License along with FFmpeg; if not, write to the Free Software
 * Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA
 */

#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/imgutils.h>
#include <libavutil/mem.h>

enum { WIDTH = 160, HEIGHT = 96, COUNT = 96, COPRIME_STRIDE = 37 };

typedef struct Reader {
    AVFormatContext *fmt;
    AVCodecContext *dec;
    AVPacket *pkt;
    AVFrame *frame;
    int draining;
} Reader;

static int next_frame(Reader *r)
{
    int ret;

    for (;;) {
        ret = avcodec_receive_frame(r->dec, r->frame);
        if (ret != AVERROR(EAGAIN))
            return ret;
        if (r->draining)
            return AVERROR_INVALIDDATA;

        ret = av_read_frame(r->fmt, r->pkt);
        if (ret == AVERROR_EOF) {
            r->draining = 1;
            ret = avcodec_send_packet(r->dec, NULL);
        } else if (ret >= 0) {
            ret = avcodec_send_packet(r->dec, r->pkt);
            av_packet_unref(r->pkt);
        }
        if (ret < 0)
            return ret;
    }
}

static int copy_pixels(const AVFrame *frame, uint8_t *pixels, int size,
                       enum AVPixelFormat expected_format)
{
    if (frame->width != WIDTH || frame->height != HEIGHT ||
        frame->format != expected_format)
        return AVERROR_INVALIDDATA;
    return av_image_copy_to_buffer(pixels, size, (const uint8_t * const *)frame->data,
                                   frame->linesize, frame->format, WIDTH, HEIGHT, 1);
}

static int check_seek(Reader *r, int n, const uint8_t *reference,
                      uint8_t *pixels, int size, enum AVPixelFormat format)
{
    int64_t target = (int64_t)n * 1001;
    int ret = av_seek_frame(r->fmt, 0, target, AVSEEK_FLAG_BACKWARD);

    if (ret < 0)
        return ret;
    avcodec_flush_buffers(r->dec);
    r->draining = 0;
    do {
        ret = next_frame(r);
        if (ret < 0)
            return ret;
        if (r->frame->best_effort_timestamp == AV_NOPTS_VALUE)
            return AVERROR_INVALIDDATA;
    } while (r->frame->best_effort_timestamp < target);

    if (r->frame->best_effort_timestamp != target ||
        copy_pixels(r->frame, pixels, size, format) != size ||
        memcmp(pixels, reference, size)) {
        fprintf(stderr, "Frame %d differs from linear decode at PTS %" PRId64 "\n",
                n, r->frame->best_effort_timestamp);
        return AVERROR_INVALIDDATA;
    }
    if (n == COUNT - 1 && next_frame(r) != AVERROR_EOF)
        return AVERROR_INVALIDDATA;
    return 0;
}

static int run(Reader *linear, Reader *seek, enum AVPixelFormat format,
               enum AVCodecID codec_id)
{
    static const int edges[] = { 95, 0, 1, 25, 24, 23, 48, 47, 49, 72, 71, 73, 95, 95, 3, 0 };
    uint8_t *reference = NULL, *pixels = NULL;
    int keys = 0, b_frames = 0, ret;
    int size = av_image_get_buffer_size(format, WIDTH, HEIGHT, 1);

    if (size < 0)
        return size;
    reference = av_malloc((size_t)COUNT * size);
    pixels = av_malloc(size);
    if (!reference || !pixels) {
        ret = AVERROR(ENOMEM);
        goto done;
    }
    for (int i = 0; i < COUNT; i++) {
        ret = next_frame(linear);
        if (ret < 0)
            goto done;
        if (linear->frame->best_effort_timestamp != (int64_t)i * 1001 ||
            copy_pixels(linear->frame, reference + (size_t)i * size, size, format) != size) {
            ret = AVERROR_INVALIDDATA;
            goto done;
        }
        keys += !!(linear->frame->flags & AV_FRAME_FLAG_KEY);
        b_frames += linear->frame->pict_type == AV_PICTURE_TYPE_B;
    }
    ret = next_frame(linear);
    if (ret != AVERROR_EOF || keys < 2 ||
        (codec_id == AV_CODEC_ID_H264 && (keys != 4 || !b_frames)) ||
        (codec_id == AV_CODEC_ID_PRORES && (keys != COUNT || b_frames))) {
        ret = AVERROR_INVALIDDATA;
        goto done;
    }

    for (int i = 0; i < (int)FF_ARRAY_ELEMS(edges); i++) {
        int n = edges[i];
        ret = check_seek(seek, n, reference + (size_t)n * size, pixels, size, format);
        if (ret < 0)
            goto done;
    }
    for (int i = 0; i < COUNT; i++) {
        int n = (COPRIME_STRIDE * i + 11) % COUNT;
        ret = check_seek(seek, n, reference + (size_t)n * size, pixels, size, format);
        if (ret < 0)
            goto done;
    }
    printf("Matched %d seeks against linear decode (%d keyframes, %d B-frames).\n",
           COUNT + (int)FF_ARRAY_ELEMS(edges), keys, b_frames);
    ret = 0;
done:
    av_free(reference);
    av_free(pixels);
    return ret;
}

static void close_reader(Reader *r)
{
    av_frame_free(&r->frame);
    av_packet_free(&r->pkt);
    avcodec_free_context(&r->dec);
    avformat_close_input(&r->fmt);
}

static int open_reader(Reader *r, const char *path, int threads,
                       enum AVCodecID *codec_id)
{
    const AVCodec *codec;
    AVStream *stream;
    int ret = avformat_open_input(&r->fmt, path, NULL, NULL);

    if (ret < 0)
        return ret;
    ret = avformat_find_stream_info(r->fmt, NULL);
    if (ret < 0)
        return ret;
    if (r->fmt->nb_streams != 1)
        return AVERROR_INVALIDDATA;
    stream = r->fmt->streams[0];
    *codec_id = stream->codecpar->codec_id;
    if ((*codec_id != AV_CODEC_ID_H264 && *codec_id != AV_CODEC_ID_HEVC &&
         *codec_id != AV_CODEC_ID_VP9 && *codec_id != AV_CODEC_ID_AV1 &&
         *codec_id != AV_CODEC_ID_PRORES) ||
        av_cmp_q(stream->time_base, (AVRational){ 1, 24000 }))
        return AVERROR_INVALIDDATA;
    codec = avcodec_find_decoder(*codec_id);
    if (!codec)
        return AVERROR_DECODER_NOT_FOUND;
    r->dec = avcodec_alloc_context3(codec);
    r->pkt = av_packet_alloc();
    r->frame = av_frame_alloc();
    if (!r->dec || !r->pkt || !r->frame)
        return AVERROR(ENOMEM);
    ret = avcodec_parameters_to_context(r->dec, stream->codecpar);
    if (ret < 0)
        return ret;
    r->dec->pkt_timebase = stream->time_base;
    r->dec->thread_count = threads;
    if (threads > 1 && (codec->capabilities & AV_CODEC_CAP_FRAME_THREADS))
        r->dec->thread_type = FF_THREAD_FRAME;
    ret = avcodec_open2(r->dec, codec, NULL);
    if (ret < 0)
        return ret;
    if (*codec_id == AV_CODEC_ID_PRORES && r->dec->profile != AV_PROFILE_PRORES_HQ)
        return AVERROR_INVALIDDATA;
    if (threads > 1 && r->dec->thread_count != threads)
        return AVERROR(ENOSYS);
    if (threads > 1 && !(r->dec->active_thread_type & FF_THREAD_FRAME) &&
        !(*codec_id == AV_CODEC_ID_AV1 && !strcmp(codec->name, "libdav1d") &&
          (codec->capabilities & AV_CODEC_CAP_OTHER_THREADS))) {
        fprintf(stderr, "%s did not enable %d frame threads\n", codec->name, threads);
        return AVERROR(ENOSYS);
    }
    return 0;
}

int main(int argc, char **argv)
{
    Reader linear = { 0 }, seek = { 0 };
    enum AVCodecID linear_id, seek_id;
    enum AVPixelFormat format;
    int thread_count = 1, ret;

    if (argc != 2 && argc != 3) {
        fprintf(stderr, "Usage: test_exact_seek fixture.mov [thread_count]\n");
        return 1;
    }
    if (argc == 3) {
        char *end;
        long count = strtol(argv[2], &end, 10);

        if (argv[2][0] < '0' || argv[2][0] > '9' || *end || count < 1 || count > 32) {
            fprintf(stderr, "thread_count must be a decimal integer from 1 to 32\n");
            return 1;
        }
        thread_count = (int)count;
    }
    ret = open_reader(&linear, argv[1], 1, &linear_id);
    if (ret < 0)
        goto done;
    ret = open_reader(&seek, argv[1], thread_count, &seek_id);
    if (ret < 0)
        goto done;
    if (linear_id != seek_id) {
        ret = AVERROR_INVALIDDATA;
        goto done;
    }
    if (linear_id == AV_CODEC_ID_PRORES)
        format = AV_PIX_FMT_YUV422P10LE;
    else
        format = linear_id == AV_CODEC_ID_H264 ? AV_PIX_FMT_YUV420P : AV_PIX_FMT_YUV420P10LE;
    printf("Decoder %s, configured threads %d, FFmpeg frame threading %s.\n",
           seek.dec->codec->name, seek.dec->thread_count,
           (seek.dec->active_thread_type & FF_THREAD_FRAME) ? "enabled" : "disabled");
    if (thread_count > 1 && !strcmp(seek.dec->codec->name, "libdav1d"))
        printf("libdav1d uses its own threading; configured count is not a worker measurement.\n");
    ret = run(&linear, &seek, format, linear_id);
done:
    close_reader(&linear);
    close_reader(&seek);
    if (ret < 0)
        fprintf(stderr, "Exact seek test failed: %s\n", av_err2str(ret));
    return ret < 0;
}
