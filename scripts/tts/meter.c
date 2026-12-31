#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <string.h>
#include <math.h>
#include <stdint.h>
typedef struct {const uint8_t* p;int len,off;} Buffer;
static int rd(void* ptr,uint8_t *dst,int n){
 Buffer* b=ptr; if(n>b->len-b->off)n=b->len-b->off;
 if(n<=0)return AVERROR_EOF;
 memcpy(dst,b->p+b->off,n);b->off+=n;return n;
}
static int64_t seek(void *ptr,int64_t off,int whence){
 Buffer* b=ptr;
 if(whence==AVSEEK_SIZE)return b->len;
 if(whence==SEEK_CUR)off+=b->off;
 if(whence==SEEK_END)off+=b->len;
 if(off<0||off>b->len)return -1;
 return b->off=(int)off;
}
int measure(const unsigned char*data,int n,int*peak){
 av_log_set_level(AV_LOG_QUIET);
 Buffer b={data,n,0}; int ret=-1;*peak=0;double seconds=0,max=0;
 AVFormatContext*f=avformat_alloc_context(); AVCodecContext*c=0;
 AVIOContext*io=avio_alloc_context(av_malloc(8192),8192,0,&b,rd,0,seek);f->pb=io;
 f->flags|=AVFMT_FLAG_CUSTOM_IO;
 AVPacket*p=av_packet_alloc(); AVFrame*frame=av_frame_alloc();
 if(avformat_open_input(&f,NULL,NULL,NULL)<0||f->nb_streams<1)goto done;
 AVCodecParameters*par=f->streams[0]->codecpar;
 const AVCodec*codec=avcodec_find_decoder(par->codec_id);if(!codec||par->codec_type!=AVMEDIA_TYPE_AUDIO)goto done;
 c=avcodec_alloc_context3(codec);
 avcodec_parameters_to_context(c,par); c->thread_count=1;
 if(avcodec_open2(c,codec,0)<0)goto done;
 ret=-2;
 while(1){
  int rc=av_read_frame(f,p); if(rc<0&&rc!=AVERROR_EOF)goto done;
  if(rc>=0&&p->stream_index!=0){av_packet_unref(p);continue;}
  if(avcodec_send_packet(c,rc<0?NULL:p)<0)goto done;
  av_packet_unref(p);int r;
  while((r=avcodec_receive_frame(c,frame))==0){
   int samples=frame->nb_samples;
   if(frame->sample_rate<=0||frame->decode_error_flags)goto done;
   seconds+=samples/(double)frame->sample_rate;
   int fmt=av_get_packed_sample_fmt(frame->format);
   if(max<.03)for(int j=0;j<samples;j++){
    double x;
    if(fmt==AV_SAMPLE_FMT_FLT)x=fabs(((float*)frame->data[0])[j]);
    else if(fmt==AV_SAMPLE_FMT_S16)x=fabs(((int16_t*)frame->data[0])[j]/32768.);
    else {ret=-3;goto done;}
    if(x>max)max=x;
   }
   av_frame_unref(frame);
  }
  if(r!=AVERROR(EAGAIN)&&r!=AVERROR_EOF)goto done;
  if(rc<0)break;
 }
 ret=(int)round(seconds*1000);*peak=max*100000;
 done: av_packet_free(&p);av_frame_free(&frame);avcodec_free_context(&c);avformat_close_input(&f);
 av_freep(&io->buffer);avio_context_free(&io);return ret;
}
