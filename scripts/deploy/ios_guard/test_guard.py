import unittest
from datetime import datetime, timezone
from decimal import Decimal
from unittest.mock import Mock, patch
import os
import monitor


class GuardTests(unittest.TestCase):
    def test_cost(self):
        self.assertIsNone(monitor.decision(Decimal('3.999'), 0, 0))
        self.assertEqual(monitor.decision(Decimal('4.00'), 0, 0), 'project_cost')

    def test_delayed_billing(self):
        self.assertEqual(monitor.decision(None, 1000*1024**3, 0), 'shared_transfer')
        self.assertEqual(monitor.decision(None, 0, 11_500_000), 'shared_requests')
        self.assertIsNone(monitor.decision(None, 999*1024**3, 11_499_999))

    @patch.dict(os.environ, ACCOUNT='example', BUDGET='budget')
    def test_ignore_prior_month(self):
        boundary = datetime(2027, 1, 1, tzinfo=timezone.utc)
        api = Mock()
        row = dict(TimePeriod=dict(Start=datetime(2026,12,1,tzinfo=timezone.utc),End=boundary),
                   ActualAmount=dict(Amount='6.8', Unit='USD'))
        api.describe_budget_performance_history.return_value = {
            'BudgetPerformanceHistory': {'BudgetedAndActualAmountsList': [row]}}
        self.assertIsNone(monitor.spend(api, boundary))
        self.assertEqual(monitor.spend(api, datetime(2026,12,30,tzinfo=timezone.utc)), Decimal('6.8'))

    @patch.dict(os.environ, FLAG='marker', KVS_ARN='store')
    @patch.object(monitor, 'traffic', return_value=(0,0))
    @patch.object(monitor, 'spend', return_value=Decimal('4.00'))
    def test_pause_and_resume(self, spend, traffic):
        sdk = Mock()
        clients = {k:Mock() for k in ['ssm','cloudwatch','budgets','cloudfront-keyvaluestore']}
        sdk.client.side_effect = lambda name,**kw:clients[name]
        ssm = clients['ssm']
        store = clients['cloudfront-keyvaluestore']
        store.describe_key_value_store.return_value={'ETag':'rev'}
        ssm.get_parameter.return_value={'Parameter':{'Value':'none'}}
        with patch.dict('sys.modules',boto3=sdk), patch.object(monitor,'datetime') as dt:
            dt.now.return_value=datetime(2026,12,31,23,59,tzinfo=timezone.utc)
            monitor.handler({},None)
            store.put_key.assert_called_once_with(KvsARN='store',Key='pause-2026-12',Value='project_cost',IfMatch='rev')
            ssm.put_parameter.assert_called_once_with(Name='marker',Type='String',Value='2026-12',Overwrite=True)
            ssm.get_parameter.return_value['Parameter']['Value']='2026-12'
            self.assertTrue(monitor.handler({},None)['paused'])
            dt.now.return_value=datetime(2027,1,1,0,1,tzinfo=timezone.utc)
            spend.return_value=Decimal('0')
            self.assertIsNone(monitor.handler({},None)['trigger'])
            self.assertEqual(store.put_key.call_count,1)
            monitor.handler({'probe':True},None)
            self.assertEqual(store.put_key.call_args.kwargs['Key'],'probe-2027-01')
            self.assertEqual(ssm.put_parameter.call_count,1)


if __name__ == '__main__':
    unittest.main()
