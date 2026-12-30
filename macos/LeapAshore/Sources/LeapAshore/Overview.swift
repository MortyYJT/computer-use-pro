import SwiftUI

struct Overview: View {
    let model: WorkspaceModel
    private var records: [ApplicationRecord] { model.active }
    private var window: [ApplicationRecord] { Array(records.prefix(5)) }
    private var todo: [ApplicationRecord] {
        Array((records.filter { $0.ready } + records.filter { !$0.ready }).prefix(3))
    }
    private var firstReady: ApplicationRecord? { records.first { model.isSample($0) && $0.ready } }

    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:25) {
                HStack(alignment:.center) {
                    Heading(title:"申请总览",hint:"\(records.count) 份进行中  ·  \(records.filter(\.ready).count) 份清单已完成")
                    Button { model.panel = .newRecord } label: { Label("添加申请",systemImage:"plus") }
                        .buttonStyle(NativeButton(kind:.primary)).disabled(model.locked)
                        .controlID("add-record")
                }
                if records.isEmpty {
                    Blank(icon:"folder",title:"还没有进行中的申请",detail:"从项目库选择感兴趣的项目，或者手动添加一份申请。")
                        .frame(height:240).outlined()
                    Button("浏览项目库") { model.page = .programs }.buttonStyle(NativeButton())
                } else {
                    VStack(spacing:14) {
                        HStack(spacing:10) {
                            Subtitle(title:"截止时间线")
                            Spacer()
                            HStack(spacing:6) {
                                Image(systemName:"calendar")
                                Text(Day.short(Day.add(0)) + " – " + Day.short(Day.add(60)))
                            }.font(.system(size:12)).foregroundStyle(Color.softInk)
                        }
                        TimelinePanel(model:model,rows:window)
                    }
                    VStack(alignment:.leading, spacing:12) {
                        HStack {
                            Subtitle(title:"接下来")
                            Spacer()
                            Button { model.page = .checklist } label: {
                                HStack(spacing:4) { Text("全部材料"); Image(systemName:"chevron.right").font(.system(size:10)) }
                            }.buttonStyle(NativeButton(kind:.quiet,compact:true))
                        }
                        if let item = firstReady {
                            HStack(spacing:14) {
                                Image(systemName:"cursorarrow.motionlines").font(.system(size:21, weight:.medium))
                                    .frame(width:40,height:40).background(Color.paper,in:RoundedRectangle(cornerRadius:11))
                                VStack(alignment:.leading,spacing:5) {
                                    Text("\(item.school) · 材料自查已完成").font(.system(size:14,weight:.semibold))
                                    Text("用虚构资料演练填写，核对后停在预览页。")
                                        .font(.system(size:12.5)).foregroundStyle(Color.softInk).lineLimit(2)
                                }
                                Spacer()
                                Button { model.delegate(item) } label: { Label("预演网申",systemImage:"play.fill") }
                                    .buttonStyle(NativeButton(kind:.primary)).disabled(!model.canPreview(item))
                                    .controlID("overview-preview")
                            }.padding(.horizontal,17).padding(.vertical,15)
                                .background(Color.inset,in:RoundedRectangle(cornerRadius:13))
                        }
                        VStack(spacing:0) {
                            ForEach(todo.filter { $0.id != firstReady?.id }) { record in
                                Button { model.open(record,at:.applications) } label: {
                                    DueRow(model:model,record:record)
                                }.buttonStyle(RowButton())
                            }
                        }
                    }
                    if model.isDemo {
                        Text("体验空间使用虚构院校与日期。清单只记录个人准备进度。")
                            .font(.system(size:11.5)).foregroundStyle(Color.muted)
                    }
                }
            }.padding(.horizontal,36).padding(.top,24).padding(.bottom,32)
                .frame(maxWidth:1120,alignment:.leading).frame(maxWidth:.infinity)
        }
    }
}

private struct DueRow: View {
    let model: WorkspaceModel
    let record: ApplicationRecord
    var body: some View {
        HStack(spacing:12) {
            Circle().stroke(model.color(for:record),lineWidth:2.4).frame(width:10,height:10)
            Text(record.school).lineLimit(1).fontWeight(.medium)
            Text(record.total == 0 ? "补充材料清单" : record.ready ? "查看申请" : "待准备 " +
                 (record.customMaterials.first { !$0.done }?.label ?? "申请材料"))
                .foregroundStyle(Color.softInk).lineLimit(1)
            Spacer()
            Text("\(record.done) / \(record.total)").monospacedDigit().foregroundStyle(Color.softInk)
            Image(systemName:"chevron.right").font(.system(size:10)).foregroundStyle(Color.muted)
        }.padding(.vertical,11).padding(.horizontal,9).font(.system(size:13))
    }
}

private struct TimelinePanel: View {
    let model: WorkspaceModel
    let rows: [ApplicationRecord]
    var body: some View {
        let left: CGFloat = 211, right: CGFloat = 87
        VStack(spacing:0) {
            HStack(spacing:0) {
                Text("学校与项目").frame(width:left,alignment:.leading)
                GeometryReader { geo in
                    ForEach(0...4,id:\.self) { i in
                        let x = 20 + (geo.size.width-40)*CGFloat(i)/4
                        let day = Day.add(15*i)
                        Text(i == 0 ? "今天" : String(day.suffix(5)).replacingOccurrences(of:"-",with:"/"))
                            .foregroundStyle(i == 0 ? Color.ink : .softInk)
                            .fontWeight(i == 0 ? .semibold : .regular).fixedSize()
                            .position(x:x,y:10)
                    }
                }.frame(height:20)
                Text("截止日期").frame(width:right,alignment:.trailing)
            }.font(.system(size:11.5)).foregroundStyle(Color.softInk)
                .padding(.vertical,10).padding(.horizontal,18).background(Color.inset)
            Rule()
            ForEach(rows) { record in
                let tint = model.color(for:record)
                Button { model.open(record) } label: {
                    HStack(spacing:0) {
                        HStack(spacing:10) {
                            RouteIcon(color:tint)
                            VStack(alignment:.leading,spacing:4) {
                                Text(record.school).font(.system(size:13.5,weight:.medium))
                                Text(record.name).font(.system(size:11.5)).foregroundStyle(Color.softInk)
                            }.lineLimit(1)
                        }.padding(.trailing,8).frame(width:left,alignment:.leading)
                        TimeTrack(days:record.remaining,tint:tint)
                        VStack(alignment:.trailing,spacing:4) {
                            Text(Day.short(record.deadline)).font(.system(size:12.5,weight:.medium))
                            if let n = record.remaining {
                                Text(record.due).font(.system(size:11.5)).foregroundStyle(n < 0 ? Color.danger : n <= 14 ? .caution : .softInk)
                            }
                        }.frame(width:right,alignment:.trailing)
                    }.frame(height:59).padding(.horizontal,18)
                }.buttonStyle(RowButton(radius:0))
                if record.id != rows.last?.id { Rule() }
            }
        }.clipShape(RoundedRectangle(cornerRadius:13)).outlined(13)
    }
}

private struct TimeTrack: View {
    let days: Int?
    let tint: Color
    var body: some View {
        Canvas { ctx, size in
            let y = size.height / 2
            let width = size.width - 40
            for i in 0...4 {
                let x = 20 + width * CGFloat(i)/4
                var rule = Path()
                rule.move(to:CGPoint(x:x,y:0))
                rule.addLine(to:CGPoint(x:x,y:size.height))
                ctx.stroke(rule,with:.color(Color.ink.opacity(i == 0 ? 0.20 : 0.085)),style:StrokeStyle(lineWidth:1,dash:[3,3]))
            }
            guard let days else { return }
            let end = 20 + width * CGFloat(min(60,max(days,0))) / 60
            var path = Path()
            path.move(to:CGPoint(x:20,y:y))
            path.addLine(to:CGPoint(x:end,y:y))
            ctx.stroke(path,with:.color(tint),style:StrokeStyle(lineWidth:4,lineCap:.round))
            ctx.fill(Path(ellipseIn:CGRect(x:16.5,y:y-3.5,width:7,height:7)),with:.color(tint))
            if days <= 60 {
                let mark = Path(ellipseIn:CGRect(x:end-5.5,y:y-5.5,width:11,height:11))
                ctx.fill(mark,with:.color(Color.paper))
                ctx.stroke(mark,with:.color(tint),lineWidth:3)
            } else {
                var tip = Path()
                tip.move(to:CGPoint(x:end-5,y:y-5))
                tip.addLine(to:CGPoint(x:end,y:y))
                tip.addLine(to:CGPoint(x:end-5,y:y+5))
                ctx.stroke(tip,with:.color(tint),style:StrokeStyle(lineWidth:3,lineCap:.round,lineJoin:.round))
            }
        }.accessibilityHidden(true)
    }
}
