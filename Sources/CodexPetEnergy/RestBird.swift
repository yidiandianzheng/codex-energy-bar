import AppKit

/// 《AI 茶叶打工日记》小乌。足爪固定，翅根和冠羽各有独立转轴。
@MainActor
enum RestBird {
    typealias F = CGFloat
    typealias P = CGPoint
    static let tea:[[F]] = [[0,0,0,0,0],[-2,1.5,22,0.2,0.35],[-4,2.5,38,0.45,0.72],[-5,3,44,0.7,0.78],[-3,2,48,0.85,0.92],[3,1,45,1,0.95],[2,2,34,0.5,0.55],[1,1,14,0.15,0.18],[0,0,0,0,0]]
    static let wing:[[F]] = [[0,0,0,0,0],[-3,2.5,0,0.55,0],[-6,5.5,0,0.9,0],[-4,6.5,8,1,0],[4,2,72,0.35,0],[7,0,108,0,0],[3,0.5,92,0,0],[-1,1.5,32,0.1,0],[0,0,0,0,0]]
    static func draw(_ style: BreakDance, _ time:F, _ x:F, _ y:F, _ size:F, _ opacity:F) {
        guard let c=NSGraphicsContext.current?.cgContext else {return}
        let drink = style == .tea
        let frames = drink ? tea : wing
        let t = max(0,time-3.6).truncatingRemainder(dividingBy:8)
        let i = Int(t), u = (1-cos((t-F(i))*F.pi))*0.5
        let k = zip(frames[i],frames[i+1]).map { $0+($1-$0)*u }
        let phase = t*F.pi/4
        let ink=0x21150f, brown=0x503629, orange=0xd68539
        func tint(_ n:Int)->CGColor {
            NSColor(srgbRed:F(n>>16)/255,green:F((n>>8)&255)/255,blue:F(n&255)/255,alpha:1).cgColor
        }
        func local(_ x:F, _ y:F, _ angle:F, _ mirror:F=1, _ draw:()->Void){
            c.saveGState();c.translateBy(x:x,y:y);c.rotate(by:angle);c.scaleBy(x:mirror,y:1)
            draw();c.restoreGState()
        }
        func curve(_ a:[F], _ fill:Int?=nil, _ w:F=1.6, _ stroke:Int=0x21150f) {
            c.beginPath();c.move(to:P(x:a[0],y:a[1]))
            for j in stride(from:2,to:a.count-5,by:6){
                c.addCurve(to:P(x:a[j+4],y:a[j+5]),control1:P(x:a[j],y:a[j+1]),control2:P(x:a[j+2],y:a[j+3]))
            }
            c.setLineWidth(w);c.setStrokeColor(tint(stroke))
            if let fill { c.closePath();c.setFillColor(tint(fill));c.drawPath(using:.fillStroke) }
            else {c.strokePath()}
        }
        func oval(_ x:F,_ y:F,_ w:F,_ h:F,_ color:Int,_ stroke:Bool=false){
            let rect=CGRect(x:x-w/2,y:y-h/2,width:w,height:h)
            c.setFillColor(tint(color));c.fillEllipse(in:rect)
            if stroke { c.setLineWidth(1.6);c.setStrokeColor(tint(ink));c.strokeEllipse(in:rect) }
        }
        c.saveGState();defer {c.restoreGState()}
        c.setAlpha(opacity);c.beginTransparencyLayer(auxiliaryInfo:nil)
        c.translateBy(x:x,y:y-282*size);c.scaleBy(x:size*2.22,y:-size*2.22)
        c.setLineCap(.round);c.setLineJoin(.round)
        for s:F in [-1,1] {
            local(28*s,-3,0,s){
                let leg:[F]=[0,-26,0,-18,0,-9,0,-3, -13,-4,-13,1,0,0, 7,5,9,3,6,0, 18,0,16,-4,4,-4, 3,-11,4,-17,4,-26]
                curve(leg,orange)
            }
        }
        local(0,-22+k[1]+1.5*sin(phase*2),k[0]*F.pi/180) {
            local(68,-24,0.09*sin(phase*3)){
                curve([-8,-10,17,-4,39,-29,25,-5,41,-8,29,5,18,6,36,13,16,19,-9,9],0x7c4b29)
            }
            local(0,-192,0.08*sin(phase*3-0.6)){
                curve([-15,4,23,-11,27,-25,28,-38,28,-50,52,-25,24,-6,51,-12,54,-38,54,-18,54,-7,42,-1,35,2,64,-6,42,11,19,10],0xb66b2e,2)
            }
            curve([-71,-109,-72,-159,-42,-195,0,-195,46,-195,74,-158,72,-107,99,-69,85,-13,43,-3,16,4,-27,3,-48,-6,-90,-25,-95,-77,-71,-109],brown,2)
            for s:F in [-1,1] {
                local(s*29,-130,0,s){
                    let h = 1-k[3]
                    if h>0.22 {
                        c.saveGState()
                        curve([-14,-1,-5,-1,5,0,16,1,15,19*h,-14,18*h,-14,-1],0xfffaf1,1.4)
                        c.clip(to:CGRect(x:-14,y:-0.3,width:29,height:11*h))
                        oval(-2,3*h,11,9*h,ink)
                        c.restoreGState()
                    } else { curve([-14,2,-7,6,7,6,16,1],nil,2) }
                    oval(20,20,11,11,0xd98640)
                }
            }
            let gap = drink ? 1+3*k[4] : 1+6*k[3]
            curve([-16,-109,-10,-98+gap,11,-98+gap,16,-109],orange)
            curve([-16,-109,-9,-130,9,-130,16,-109,7,-112,-7,-112,-16,-109],orange)
            for s:F in [-1,1] {
                let lift = drink && s<0 ? -0.82-0.38*k[4] : k[2]*F.pi/180
                local(s*67,-92,-s*lift,s) {
                    curve([0,-3,19,11,27,53,10,72,3,81,-13,66,-12,41,-13,12,-8,-4,0,-3],0x4c3225,1.8)
                    curve([-7,47,-6,58,1,61,1,50,3,63,10,61,9,48],nil,1.4)
                }
            }
            if drink {
                local(-45+42*k[4],-68-39*k[4],-0.13*k[4]){
                    for j:F in [-1,1] {
                        local(j*8,-8,0) {
                            c.saveGState();c.setAlpha(0.38*(1-k[4]))
                            curve([0,0,-10,-10,11,-17,4*sin(phase*3+j),-30],nil,2,0xfff0d3)
                            c.restoreGState()
                        }
                    }
                    oval(0,30,36,8,0xfff4db,true)
                    curve([-28,0,-25,15,-23,32,0,31,21,31,25,17,28,0],0xfff9ee,1.7)
                    oval(0,0,57,13,0xfff9ee,true);oval(0,1,46,7,0x8c4719)
                    curve([-23,9,-40,7,-39,25,-24,23,-18,22,-17,17,-23,16,-14,14,-18,10,-23,9],brown)
                }
            }
        }
        c.endTransparencyLayer()
    }
}
