"""Generate the Tokyo CloudFormation stack for the scheduled mirror guard."""
from pathlib import Path
import json

NAME = 'china-textbook-ios-guard'
BUDGET = 'congcong-school-delivery-5usd'
FLAG = '/' + NAME + '/last-paused-month'


def ref(key):
    return {'Ref': key}


def attr(key, field='Arn'):
    return {'Fn::GetAtt': [key, field]}


def sub(value):
    return {'Fn::Sub': value}


def resource(kind, **kwargs):
    return {'Type': 'AWS::' + kind, 'Properties': kwargs}


def allow(actions, arn):
    return dict(Effect='Allow', Action=actions, Resource=arn)


def template():
    resources = {}
    resources['Store'] = resource('CloudFront::KeyValueStore', Name=NAME, Comment='Monthly iOS fallback pause flags')
    resources['Flag'] = resource('SSM::Parameter', Name=FLAG, Type='String', Value='none', Tier='Standard')
    resources['Logs'] = resource('Logs::LogGroup', LogGroupName='/aws/lambda/' + NAME, RetentionInDays=7)
    resources['Role'] = resource('IAM::Role',
        AssumeRolePolicyDocument={'Version': '2012-10-17', 'Statement': [
            dict(Effect='Allow', Principal={'Service': 'lambda.amazonaws.com'}, Action='sts:AssumeRole')
        ]},
        Policies=[{'PolicyName': 'CheckAndPauseMirror', 'PolicyDocument': {
            'Version': '2012-10-17', 'Statement': [
                allow('budgets:ViewBudget', sub('arn:aws:budgets::${AWS::AccountId}:budget/' + BUDGET)),
                allow(['cloudwatch:GetMetricStatistics', 'cloudwatch:ListMetrics'], '*'),
                allow(['ssm:GetParameter', 'ssm:PutParameter'],
                      sub('arn:aws:ssm:${AWS::Region}:${AWS::AccountId}:parameter' + FLAG)),
                allow(['cloudfront-keyvaluestore:DescribeKeyValueStore', 'cloudfront-keyvaluestore:PutKey'], attr('Store')),
                allow(['logs:CreateLogStream', 'logs:PutLogEvents'], attr('Logs')),
            ]}}])
    resources['Monitor'] = resource('Lambda::Function',
        FunctionName=NAME, Role=attr('Role'), Handler='index.handler', Runtime='python3.13',
        Architectures=['x86_64'], Timeout=65, MemorySize=192, Layers=[ref('CrtLayer')],
        Code={'ZipFile': Path(__file__).with_name('monitor.py').read_text()},
        Environment={'Variables': {'ACCOUNT': ref('AWS::AccountId'), 'FLAG': ref('Flag'),
                                   'DISTRIBUTION': ref('WebDistribution'), 'KVS_ARN': attr('Store'), 'BUDGET': BUDGET}})
    resources['Tick'] = resource('Events::Rule', ScheduleExpression='rate(5 minutes)', State='ENABLED',
                                 Targets=[dict(Arn=attr('Monitor'), Id='Monitor')])
    resources['Invoke'] = resource('Lambda::Permission', FunctionName=ref('Monitor'),
                                   Action='lambda:InvokeFunction', Principal='events.amazonaws.com', SourceArn=attr('Tick'))
    return dict(AWSTemplateFormatVersion='2010-09-09',
                Parameters={'CrtLayer': {'Type': 'String'}, 'WebDistribution': {'Type': 'String'}},
                Resources=resources, Outputs={'StoreArn': {'Value': attr('Store'), 'Export': {'Name': NAME + '-arn'}}})


if __name__ == '__main__':
    print(json.dumps(template(), indent=2))
