// Fully synthetic host input. The fixture defines only the controls and
// dependencies. The engine never receives the test oracle or submission log.
export const applicant = Object.freeze({
  name: '林一禾', email: 'yihe@example.invalid', phone: '000-1234-5678',
  university: '云杉理工学院', degree: '本科', graduation: '2028-06',
  city: '上海', district: '浦东新区', role: '软件开发实习生', project: '萤火书架',
  description: '为校园图书角设计借阅记录和到期提醒，支持按书名、作者检索。',
  available: '2027-01-15',
})
export const correction = Object.freeze({ city: '杭州', district: '西湖区' })

export function isPreviewLocation(city, district) {
  return [applicant, correction].some(p => p.city === city && p.district === district)
}

export function application(values = applicant) {
  const field = (key, labels, kind = 'fill') =>
    ({ key, labels, kind, value: values[key], allowHandEdit: key === 'description' })
  return { submit: false, preview: '核对申请', pages: [
    { name: '个人与教育', next: '下一页', fields: [
      field('name', ['姓名', '申请人姓名']),
      field('email', ['邮箱', '电子邮箱']),
      field('phone', ['电话', '联系电话']),
      field('university', ['学校', '就读院校']),
      field('degree', ['学历', '最高学历'], 'select'),
      field('graduation', ['毕业日期', '预计毕业月份']),
    ] },
    { name: '意向与项目', next: '检查填写结果', fields: [
      field('city', ['期望城市', '工作城市'], 'select'),
      field('district', ['区县', '意向区县'], 'select'),
      field('role', ['岗位', '申请职位']),
      field('project', ['项目名', '项目名称']),
      field('description', ['项目描述', '项目简介']),
      field('available', ['到岗日期', '最早到岗日']),
    ] },
  ] }
}
