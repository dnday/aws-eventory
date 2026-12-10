"""Architecture diagram in plain AWS-icon style (like a draw.io diagram)."""
import os
import sys
from reportlab.lib import colors
from reportlab.platypus import Flowable

IC = os.path.join(os.path.dirname(os.path.abspath(__file__)), "icons") + os.sep
AWSLOGO = IC + "aws.png"
LINE = colors.HexColor("#545B64")
TEAL = colors.HexColor("#00A4A6")
F, FB = "Times-Roman", "Times-Bold"


class AwsArch(Flowable):
    W, H = 850, 500

    def __init__(self, scale=1.0):
        super().__init__()
        self.s = scale
        self.width, self.height = self.W * scale, self.H * scale

    # helpers -----------------------------------------------------------
    def icon(self, img, cx, cy, l1, l2=None, size=40, side="below", grey=False):
        c = self.canv
        if img.startswith("#"):   # ikon vektor: kotak warna kategori AWS + singkatan layanan
            color, glyph = img.split(" ", 1)
            c.setFillColor(colors.HexColor(color))
            c.roundRect(cx - size / 2, cy - size / 2, size, size, 3, stroke=0, fill=1)
            c.setFillColor(colors.white); c.setFont(FB, size * 0.3 if len(glyph) <= 3 else size * 0.24)
            c.drawCentredString(cx, cy - size * 0.1, glyph)
        else:
            c.drawImage(IC + img, cx - size / 2, cy - size / 2, size, size, mask="auto")
        col = colors.HexColor("#8A9099") if grey else colors.black
        c.setFillColor(col)
        if side == "below":
            c.setFont(F, 8)
            c.drawCentredString(cx, cy - size / 2 - 11, l1)
            if l2:
                c.setFont(F, 7.5)
                c.drawCentredString(cx, cy - size / 2 - 21, l2)
        else:
            c.setFont(F, 8)
            c.drawString(cx + size / 2 + 6, cy + 2, l1)
            if l2:
                c.setFont(F, 7.5)
                c.drawString(cx + size / 2 + 6, cy - 8, l2)

    def path(self, pts, dash=None, head=True, color=LINE, width=0.9):
        c = self.canv
        c.setStrokeColor(color)
        c.setLineWidth(width)
        c.setDash(*dash) if dash else c.setDash()
        p = c.beginPath()
        p.moveTo(*pts[0])
        for x, y in pts[1:]:
            p.lineTo(x, y)
        c.drawPath(p, stroke=1, fill=0)
        c.setDash()
        if head:
            (x1, y1), (x2, y2) = pts[-2], pts[-1]
            import math
            a = math.atan2(y2 - y1, x2 - x1)
            L, w = 6.5, 3.2
            bx, by = x2 - L * math.cos(a), y2 - L * math.sin(a)
            px, py = -math.sin(a) * w, math.cos(a) * w
            c.setFillColor(color)
            h = c.beginPath()
            h.moveTo(x2, y2); h.lineTo(bx + px, by + py); h.lineTo(bx - px, by - py); h.close()
            c.drawPath(h, stroke=0, fill=1)

    def label(self, x, y, t, anchor="middle", size=7.5, color=LINE):
        c = self.canv
        c.setFont(F, size)
        c.setFillColor(color)
        {"middle": c.drawCentredString, "start": c.drawString, "end": c.drawRightString}[anchor](x, y, t)

    # drawing -----------------------------------------------------------
    def draw(self):
        c = self.canv
        c.saveState()
        c.scale(self.s, self.s)
        grey = colors.HexColor("#9AA0A8")
        APIGW, DDB, COG = "#8C4FFF API", "#C925D1 DDB", "#DD344C COG"
        XRAY, BUDGET = "#E7157B X-Ray", "#7AA116 $"

        # AWS Cloud group
        c.setStrokeColor(colors.HexColor("#232F3E")); c.setLineWidth(0.9)
        c.rect(112, 8, 733, 482, stroke=1, fill=0)
        c.setFillColor(colors.HexColor("#232F3E"))
        c.rect(112, 472, 20, 18, stroke=0, fill=1)
        c.drawImage(AWSLOGO, 114, 475, 16, 12, mask="auto", preserveAspectRatio=True)
        c.setFillColor(colors.black); c.setFont(FB, 8.5)
        c.drawString(138, 478, "AWS Cloud")

        # Region group
        c.setStrokeColor(TEAL); c.setDash(4, 2.5)
        c.rect(250, 20, 585, 445, stroke=1, fill=0)
        c.setDash()
        c.setFillColor(TEAL); c.setFont(F, 8)
        c.drawString(258, 453, "Region ap-southeast-2 (Sydney)")

        # Lambda group (1 role per fungsi)
        c.setStrokeColor(colors.HexColor("#D86613")); c.setDash(3, 2)
        c.rect(395, 105, 110, 270, stroke=1, fill=0)
        c.setDash()
        c.setFillColor(colors.HexColor("#D86613")); c.setFont(F, 7)
        c.drawCentredString(450, 109, "1 IAM role per Lambda")

        # icons
        self.icon("users.png", 55, 260, "Peserta &", "penyelenggara")
        self.icon("cloudfront.png", 185, 400, "Amazon CloudFront", "HTTPS + OAC")
        self.icon(BUDGET, 185, 60, "AWS Budgets", "batas USD 1", size=36)
        self.icon("s3.png", 330, 415, "Amazon S3", "frontend (privat)")
        self.icon(APIGW, 310, 260, "API Gateway", "HTTP API + JWT")
        self.icon(COG, 310, 160, "Amazon Cognito", "User Pool, grup")
        self.icon("lambda.png", 450, 330, "media-service", "presigned URL poster")
        self.icon("lambda.png", 450, 260, "event-service", "CRUD acara")
        self.icon("lambda.png", 450, 160, "presignup", "trigger Cognito", size=34)
        self.icon("s3.png", 620, 330, "Amazon S3", "poster acara (privat)")
        self.icon(DDB, 620, 260, "Amazon DynamoDB", "eventory-events + 2 GSI")
        self.icon("lambda_faded.png", 760, 260, "booking-service", "rencana", size=34, grey=True)
        self.icon("lambda.png", 310, 60, "cost-guard", "putus API + Lambda", size=34)
        self.icon("cloudwatch.png", 450, 60, "CloudWatch", "Logs + Dashboard", size=36)
        self.icon(XRAY, 545, 60, "AWS X-Ray", "tracing", size=36)
        self.icon("cwalarm.png", 640, 60, "CloudWatch Alarm", "Errors, 5xx", size=36)
        self.icon("sns.png", 760, 60, "Amazon SNS", "email admin", size=36)
        c.drawImage(IC + "cloudformation.png", 640, 430, 20, 20, mask="auto")
        self.label(665, 436, "Dibuat dari template AWS SAM", anchor="start", size=7)

        # users -> CloudFront (website)
        self.path([(55, 282), (55, 400), (163, 400)])
        self.label(85, 405, "HTTPS")
        # users -> API Gateway
        self.path([(77, 260), (288, 260)])
        self.label(180, 265, "HTTPS + ID token")
        # users -> Cognito
        self.path([(55, 238), (55, 160), (288, 160)])
        self.label(180, 165, "daftar / login (Cognito)", size=6.5)
        # API GW <-> Cognito (verifikasi JWT)
        self.path([(310, 238), (310, 184)], dash=(3, 2))
        self.label(314, 208, "verifikasi JWT", anchor="start", size=6.5)
        # Cognito -> presignup
        self.path([(332, 160), (433, 160)])
        # API GW -> Lambda
        c.setFillColor(LINE); c.circle(370, 260, 1.8, stroke=0, fill=1)
        self.path([(332, 260), (428, 260)])
        self.path([(370, 260), (370, 330), (428, 330)])
        self.label(398, 264, "/events")
        self.label(398, 334, "/uploads")

        # CloudFront -> buckets
        self.path([(207, 400), (240, 400), (240, 415), (308, 415)])
        c.setFillColor(LINE); c.circle(240, 415, 1.8, stroke=0, fill=1)
        self.path([(240, 415), (240, 440), (620, 440), (620, 352)])
        self.label(440, 444, "/photos/*")

        # functions -> data
        self.path([(472, 330), (598, 330)])
        self.label(535, 334, "presigned PUT")
        self.path([(472, 260), (598, 260)])
        self.label(535, 264, "query / put bersyarat")

        # monitoring
        self.path([(450, 105), (450, 78)])
        self.label(454, 90, "log, metrik", anchor="start", size=6.5)
        self.path([(658, 60), (742, 60)])
        self.path([(203, 60), (293, 60)])
        self.label(248, 64, "> USD 0.50", size=6.5)

        # pengingat harian
        self.icon("#E7157B Sched", 760, 175, "EventBridge", "Scheduler 07.00", size=32)
        self.icon("lambda.png", 620, 175, "reminder", "acara besok", size=32)
        self.icon("#E7157B SQS", 545, 175, "Amazon SQS", "DLQ", size=28)
        self.path([(744, 175), (636, 175)])
        self.path([(620, 191), (620, 238)])
        self.path([(744, 168), (705, 168), (705, 122), (515, 122), (515, 175), (529, 175)], dash=(3, 2))
        self.label(600, 126, "gagal 2x", size=6.5)
        self.path([(636, 165), (690, 165), (690, 100), (760, 100), (760, 78)])
        self.label(725, 104, "pengingat", size=6.5)

        # planned
        self.path([(743, 260), (642, 260)], dash=(4, 3), color=grey)
        c.restoreState()


if __name__ == "__main__":
    from reportlab.pdfgen import canvas
    out = sys.argv[1]
    cv = canvas.Canvas(out, pagesize=(AwsArch.W + 10, AwsArch.H + 10))
    a = AwsArch()
    a.drawOn(cv, 5, 5)
    cv.save()
