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

enum { WIDTH = 160, HEIGHT = 96, COUNT = 96, COPRIME_STRIDE = 37, SIZE = WIDTH * HEIGHT * 3 / 2 };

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

static int copy_pixels(const AVFrame *frame, uint8_t *pixels)
{
    if (frame->width != WIDTH || frame->height != HEIGHT ||
        frame->format != AV_PIX_FMT_YUV420P)
        return AVERROR_INVALIDDATA;
    return av_image_copy_to_buffer(pixels, SIZE, (const uint8_t * const *)frame->data,
                                   frame->linesize, frame->format, WIDTH, HEIGHT, 1);
}

static int check_seek(Reader *r, int n, const uint8_t *reference)
{
    uint8_t pixels[SIZE];
    int64_t target = n * 1001;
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
        copy_pixels(r->frame, pixels) != SIZE ||
        memcmp(pixels, reference, SIZE)) {
        fprintf(stderr, "Frame %d differs from linear decode at PTS %" PRId64 "\n",
                n, r->frame->best_effort_timestamp);
        return AVERROR_INVALIDDATA;
    }
    return 0;
}

static int run(Reader *r)
{
    static uint8_t reference[COUNT][SIZE];
    static const int edges[] = { 95, 0, 1, 25, 24, 23, 48, 47, 49, 72, 71, 73, 95, 95, 3, 0 };
    int keys = 0, b_frames = 0, ret;

    for (int i = 0; i < COUNT; i++) {
        ret = next_frame(r);
        if (ret < 0)
            return ret;
        if (r->frame->best_effort_timestamp != i * 1001 ||
            copy_pixels(r->frame, reference[i]) != SIZE)
            return AVERROR_INVALIDDATA;
        keys += !!(r->frame->flags & AV_FRAME_FLAG_KEY);
        b_frames += r->frame->pict_type == AV_PICTURE_TYPE_B;
    }
    if (next_frame(r) != AVERROR_EOF || keys != 4 || !b_frames)
        return AVERROR_INVALIDDATA;

    for (int i = 0; i < (int)FF_ARRAY_ELEMS(edges); i++) {
        ret = check_seek(r, edges[i], reference[edges[i]]);
        if (ret < 0)
            return ret;
    }
    for (int i = 0; i < COUNT; i++) {
        int n = (COPRIME_STRIDE * i + 11) % COUNT;
        ret = check_seek(r, n, reference[n]);
        if (ret < 0)
            return ret;
    }
    printf("Matched %d seeks against linear decode (%d B-frames).\n",
           COUNT + (int)FF_ARRAY_ELEMS(edges), b_frames);
    return 0;
}

int main(int argc, char **argv)
{
    Reader r = { 0 };
    const AVCodec *codec = avcodec_find_decoder(AV_CODEC_ID_H264);
    AVStream *stream;
    int thread_count = 1;
    int ret;

    if ((argc != 2 && argc != 3) || !codec) {
        fprintf(stderr, "Usage: test_exact_seek fixture.mov [thread_count] (requires H.264 decoder)\n");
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
    ret = avformat_open_input(&r.fmt, argv[1], NULL, NULL);
    if (ret < 0)
        goto done;
    ret = avformat_find_stream_info(r.fmt, NULL);
    if (ret < 0)
        goto done;
    ret = AVERROR_INVALIDDATA;
    if (r.fmt->nb_streams != 1)
        goto done;
    stream = r.fmt->streams[0];
    if (stream->codecpar->codec_id != AV_CODEC_ID_H264 ||
        av_cmp_q(stream->time_base, (AVRational){ 1, 24000 }))
        goto done;

    r.dec = avcodec_alloc_context3(codec);
    r.pkt = av_packet_alloc();
    r.frame = av_frame_alloc();
    if (!r.dec || !r.pkt || !r.frame) {
        ret = AVERROR(ENOMEM);
        goto done;
    }
    ret = avcodec_parameters_to_context(r.dec, stream->codecpar);
    if (ret < 0)
        goto done;
    r.dec->pkt_timebase = stream->time_base;
    r.dec->thread_count = thread_count;
    if (thread_count > 1)
        r.dec->thread_type = FF_THREAD_FRAME;
    ret = avcodec_open2(r.dec, codec, NULL);
    if (ret < 0)
        goto done;
    if (thread_count > 1 && (r.dec->thread_count != thread_count ||
                             !(r.dec->active_thread_type & FF_THREAD_FRAME))) {
        fprintf(stderr, "H.264 decoder did not enable %d frame threads\n", thread_count);
        ret = AVERROR(ENOSYS);
        goto done;
    }
    ret = run(&r);
    if (ret >= 0 && thread_count > 1)
        printf("Used %d frame threads.\n", r.dec->thread_count);
done:
    av_frame_free(&r.frame);
    av_packet_free(&r.pkt);
    avcodec_free_context(&r.dec);
    avformat_close_input(&r.fmt);
    if (ret < 0)
        fprintf(stderr, "Exact seek test failed: %s\n", av_err2str(ret));
    return ret < 0;
}
