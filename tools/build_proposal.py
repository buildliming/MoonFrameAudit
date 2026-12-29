from reportlab.pdfgen import canvas
from reportlab.lib.pagesizes import A4
from reportlab.pdfbase import pdfmetrics as fonts
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.lib.colors import HexColor as col
from pathlib import Path
from release_summary import cases, lines, n, totals, rows
import argparse
from pypdf import PdfReader

for face,file in [('cn','msyh.ttc'),('strong','msyhbd.ttc'),('latin','arialbd.ttf'),('mono','consola.ttf')]:
    fonts.registerFont(TTFont(face, 'C:/Windows/Fonts/'+file,subfontIndex=0))
W,H=A4
parser=argparse.ArgumentParser(description="Rebuild the one-page application with ReportLab and Windows fonts.")
parser.add_argument("--output",type=Path,default=Path("out/项目申报书-0.2.0.pdf"))
args=parser.parse_args()
args.output.parent.mkdir(exist_ok=True,parents=True)
path=str(args.output)
doc=canvas.Canvas(path,pagesize=A4,pageCompression=1,invariant=1)
doc.setTitle("MoonFrameAudit · 项目申报书")
doc.setAuthor("buildliming")
doc.setSubject("2026 年 12 月 MoonBit 生态建设 · 视频处理")
navy="#132E3A"
ink="#233F4A"
teal="#006F67"
muted="#4A6570"
line="#CDDCDD"
left=36
right=W-left
def txt(x,t,v,size=10,face="cn",color=ink,align="left",href=None):
    width=fonts.stringWidth(v,face,size)
    if align=="right":x-=width
    if align=="center":x-=width/2
    assert x+width<=W-27 and x>=26,(x,width,v)
    doc.setFillColor(col(color));doc.setFont(face,size);doc.drawString(x,H-t,v)
    if href:
        doc.linkURL(href,(x,H-t-2,x+width,H-t+size),relative=0,thickness=0)
def rect(x,top,w,h,c):
    doc.setFillColor(col(c));doc.rect(x,H-top-h,w,h,stroke=0,fill=1)
def heading(n,title,y):
    txt(left,y,f"{n:02}",11,"latin",teal)
    txt(left+23,y,title,12,"strong",navy)
def body(y,*lines):
    for i,v in enumerate(lines):txt(left+23,y+15.4*i,v,10.05)
def rule(t):
    rect(left,t,right-left,0.65,line)

repo="https://github.com/buildliming/MoonFrameAudit"

rect(left,24,24,3,teal)
txt(left,44,"MOONBIT    /    2026.12",10,"latin",teal)
txt(right,44,"项目申报书     ·     生态建设    /    视频处理",10,"strong",muted,"right")
rule(55)
txt(left,87,"01",11,"latin",teal)
txt(left+23,88,"MoonFrameAudit",26,"latin",navy)
txt(right,86,"纯 MoonBit 视频核验库   /   0.2.0",13.8,"strong",teal,"right")
heading(2,"项目简介",118)
body(137,"如果导出时先少一帧，随后又重复一帧，片长依旧相同。按相同帧号比较，错位的部分会连续报错。",
     "本项目先找出参考片与交付片中对应的画面，再给出两侧的异常帧段、时间和变化区域。")
heading(3,"项目方向与通用性",180)
body(199,"面向视频处理和内容质检。核心库只依赖 MoonBit 标准库，支持 8 位亮度平面、RGBA 帧和 Y4M 流。",
     "聚焦两版画面的时序对应关系，与既有图像解码、标注增强和掩码矢量化项目分工明确。")
heading(4,"完整预期使用场景",241)
for y,title,desc in [(262,"转码验收","从母版建立一次索引，核验多份交付片，按离线报告中的异常时间和代表帧复查。"),
                     (281,"渲染回归","将两轮渲染结果接入持续集成，通过 JSON 和退出码定位出错帧及受影响的画面区域。"),
                     (300,"标记迁移","串联多轮剪辑的对应表，迁移审核区间与 SRT 字幕，逐条记录拆分和删除。")]:
    txt(left+23,y,title,10,"strong",teal);txt(left+81,y,desc,9.9)
heading(5,"核心功能与验证",329)
body(348,"程序按 16 × 12 亮度网格对齐帧序列。对已同步的画面逐像素比较 Y、Cb、Cr 三个通道，",
     "以 NumPy 独立核对各通道误差和分块相似度。单片检查可提示黑白屏、停帧、跳变和闪帧。")
rect(left,380,right-left,144,"#F0F6F5")
txt(51,401,"实拍回归   /   精确定位的编辑数",11.3,"strong",navy)
txt(right-14,401,f"Xiph   /   {len(rows)} 段   /   {totals['frames']:,} 帧   /   {n} 处程序注入",9.2,"cn",muted,"right")
for y,key,title,color in [(422,"raw","未转码 · 默认模式","#407989"),(441,"lossless_grid","未转码 · 精确网格",teal),(460,"transcoded","转码后 · 默认模式","#AE6236")]:
    value=totals[key]["hits"]
    txt(51,y,title,9.3,"cn",ink)
    rect(162,y-8,319,8,"#D4E3E3")
    rect(162,y-8,319*value/n,8,color)
    txt(right-14,y,f"{value} / {n}",10,"latin",navy,"right")
txt(51,480,"统一注入缺帧、重复、插入和局部改动。类别及两侧帧区间同时吻合才计入。转码使用 H.264 CRF 23。",9.45)
txt(51,495,"低运动片段仍有漏检。精确网格模式适用于无损剪辑，结果仅反映这一组开发回归用例。",9.45)
txt(51,512,"查看全部输入、预期、漏检与逐片记录",9.3,"strong",teal,href=repo+"/blob/default/docs/verification.md")
txt(right-14,512,"Mooncakes   /   shunge/moonframeaudit",9.4,"latin",teal,"right","https://mooncakes.io/docs/shunge/moonframeaudit")
txt(left+23,547,f"{lines:,} 行核心 MoonBit 代码",10.4,"strong",teal)
txt(left+187,547,f"四个后端各 {cases} 项测试",10.1,"strong",teal)
txt(left+352,547,f"{totals['input_cues_checked']:,} 条生成字幕逐条核对",10.1,"strong",teal)
txt(left+23,564,"行数排除测试、示例、命令行、生成与转发接口、注释和空行。",9.4,"cn",muted)
heading(6,"项目类型",591)
body(610,"原创新建工具库，采用 MIT 许可证。AI 辅助实现、测试和文档整理，仓库提供算法说明与验证脚本。")
heading(7,"移植来源与参考",638)
body(657,"未移植第三方源码。流格式参照 YUV4MPEG2 手册，FFmpeg 用于构造测试片及编解码验证。")
txt(left+23,675,"YUV4MPEG2 格式手册",9.3,"strong",teal,href="https://manpages.debian.org/bookworm/mjpegtools/yuv4mpeg.5.en.html")
txt(left+161,675,"FFmpeg",9.3,"strong",teal,href="https://ffmpeg.org/")
txt(left+238,675,"Mooncakes 同类项目调研",9.3,"strong",teal,href=repo+"/blob/default/docs/scope.md")
heading(8,"GitHub 仓库与复现",702)
txt(left+23,723,repo,11,"latin",teal,href=repo)
txt(right-84,723,"提交历史",9.3,"strong",teal,"right",repo+"/commits/default/")
txt(right,723,"自动验证",9.3,"strong",teal,"right",repo+"/actions")
rect(left+23,737,right-left-23,27,"#EAF1F3")
txt(left+33,755,"moon run example --target wasm-gc",11,"mono",navy)
txt(left+23,781,"克隆仓库后可运行上述示例。直接打开 docs/review.html 即可离线复查测试片的四段差异。",9.7)
rule(799)
txt(left,816,"buildliming    /    MoonFrameAudit",9,"latin",muted)
txt(right,816,"1  /  1",9,"latin",muted,"right")
doc.showPage();doc.save()
pdf=PdfReader(path)
text=pdf.pages[0].extract_text()
assert len(pdf.pages)==1
for term in ("MoonFrameAudit","纯 MoonBit 视频核验库   /   0.2.0",f"{lines:,}",f"{totals['frames']:,}",repo,"项目类型"):
    assert term in text,term
print(len(pdf.pages),len(pdf.pages[0]['/Annots']),len(text))
