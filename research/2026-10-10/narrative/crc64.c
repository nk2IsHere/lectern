/* reads NUL- or newline-separated strings on stdin, prints "%016llx\t%s\n" with CRC-64/ECMA-182 of lowercased bytes */
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include <ctype.h>
static uint64_t T[256];
int main(void){
  for(int i=0;i<256;i++){uint64_t c=(uint64_t)i<<56;for(int k=0;k<8;k++)c=(c&(1ULL<<63))?(c<<1)^0x42F0E1EBA9EA3693ULL:(c<<1);T[i]=c;}
  static char line[1<<16];
  while(fgets(line,sizeof line,stdin)){
    size_t n=strlen(line); while(n&&(line[n-1]=='\n'||line[n-1]=='\r'))line[--n]=0;
    uint64_t c=0; for(size_t i=0;i<n;i++){unsigned char b=(unsigned char)tolower((unsigned char)line[i]); c=T[((c>>56)^b)&0xFF]^(c<<8);}
    printf("%016llx\t%s\n",(unsigned long long)c,line);
  }
  return 0;
}
