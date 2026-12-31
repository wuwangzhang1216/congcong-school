# 聪聪学堂AWS 下载费用保护

iOS 1.1 构建 8 起优先尝试东京 S3 的 CloudFront 地址，暂停期间自动改用 GitHub Releases。构建 7 的顺序相反。

东京的 `china-textbook-ios-guard` 栈只管理 iOS 资源包的暂停标记及监控。CloudFront 的 `china-textbook-web` 栈保留原站点和域名。发布网站时，`aws-static-site.py` 检测到同名导出项会自动保留检查逻辑。

## 每月规则

- AWS Budgets 中的 `congcong-school-delivery-5usd` 跟踪带有 `Project=ChinaTextbookStudyFree` 成本分配标签的资源。预算为每月 5 美元，超过 80%、100% 或预测超过 100% 时由 AWS 通知现有账单邮箱。账号原有预算保持不变。
- EventBridge 每 5 分钟调用一次 `monitor.py`。以下条件只要满足其一就写入暂停标记。项目当月实际费用达到 4 美元，或账号内 CloudFront 当月合计下载量达到 1,000 GiB，或当月合计请求数达到 1,150 万。共享流量和请求数是为应对账单延迟而设置的提前保护，其他站点的用量也可能触发。
- 规则只拦截 `/ios/` 下的新请求，包括已缓存的对象。暂停时返回 503 并禁止缓存该响应。GitHub 主地址、网站、隐私页、已安装的课本及 S3 原始对象不受此规则影响。
- CloudFront 根据 UTC 自行生成当月键名 `pause-YYYY-MM`。下个月 1 日 00:00 UTC（北京时间 08:00）不再匹配旧键，无需人工复位。标准 SSM 参数只用来去重，同月已写入时不再轮询 KVS 控制面。
- 这是提前保护。[账单可能延迟](https://docs.aws.amazon.com/cost-management/latest/userguide/budgets-managing-costs.html)，监控、规则生效和在途下载也存在时间差。S3 存储、网站、监控和被拒绝请求仍可能产生费用，无法承诺账单一定低于 5 美元。

## 检查与维护

```sh
python3 scripts/deploy/ios_guard/test_guard.py
aws logs tail /aws/lambda/china-textbook-ios-guard --region ap-northeast-1 --since 30m
aws ssm get-parameter --region ap-northeast-1 --name /china-textbook-ios-guard/last-paused-month --query Parameter.Value
```

如需改动监控，先生成模板，复用现有图层和站点编号。仅修改 `edge.js` 时通过网站栈更新边缘函数。检查变更集，保留站点分发和存储桶。

```sh
python3 scripts/deploy/ios_guard/stack.py > /tmp/congcong-guard.json
aws cloudformation deploy --region ap-northeast-1 --stack-name china-textbook-ios-guard \
  --template-file /tmp/congcong-guard.json --capabilities CAPABILITY_IAM \
  --tags Project=ChinaTextbookStudyFree --no-execute-changeset
```

首次部署需提供 WebDistribution 和 CrtLayer 参数。当前图层为 Python 3.13 x86_64 的 awscrt 0.38.3，安装在图层压缩包的 python/ 目录，用于 CloudFront KeyValueStore 的签名。用于集成检查的 `{"probe": true}` 事件只写 `probe-YYYY-MM`。生产代码不读取这个键。无需修改真实费用或暂停线上用户进行测试。
