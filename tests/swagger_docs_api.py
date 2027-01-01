"""Read-only checks of the published Swagger documentation; creates no game data."""
from integration_api import request, expect

spec = expect(200, request('GET', '/swagger/v1/swagger.json'))
operations = [(path, method, operation) for path, item in spec['paths'].items()
              for method, operation in item.items() if method in ['get', 'post', 'put', 'delete']]
assert len(operations) == 22
for path, method, operation in operations:
    assert operation.get('summary'), (method, path)
    assert len(operation.get('description', '')) > 80, (method, path)
    for parameter in operation.get('parameters', []):
        assert parameter.get('description') and 'example' in parameter, parameter
    if path.startswith('/api/auth/'):
        assert operation.get('security') == [], path
    else:
        assert '401' in operation['responses'], path
    if 'requestBody' in operation:
        content = operation['requestBody']['content']['application/json']
        assert content.get('examples'), (method, path)
        for example in content['examples'].values():
            assert isinstance(example['value'], dict), example

paths = spec['paths']
action = paths['/api/games/{gameId}/cards/action']['post']
examples = action['requestBody']['content']['application/json']['examples']
assert len(examples) == 7
values = [example['value'] for example in examples.values()]
assert any(v.get('targetZone') == 'hand' and 'targetCardInstanceId' not in v for v in values)
assert any(v.get('targetZone') == 'table' and v.get('targetCardInstanceId') for v in values)
choices = paths['/api/games/{gameId}/decisions/{decisionId}']['post']['requestBody']['content']['application/json']['examples']
assert {v['value']['choice'] for v in choices.values()} == {'accept', 'parry', 'discard_weapon'}
assert '201' in paths['/api/auth/register']['post']['responses']
assert '200' not in paths['/api/auth/register']['post']['responses']
assert '204' in paths['/api/games/{gameId}/players/me']['delete']['responses']
schemas = spec['components']['schemas']
assert schemas['ActionRequest']['required'] == ['cardInstanceId']
assert schemas['DecisionRequest']['required'] == ['choice']
assert set(schemas['WeaponRequest']['required']) == {'cardInstanceId', 'targetPlayerId'}
for schema in ['ActionRequest', 'DecisionRequest', 'WeaponRequest', 'RegisterRequest', 'LoginRequest', 'CreateGameRequest', 'PropertyRequest', 'DiscardRequest']:
    assert all(field.get('description') for field in schemas[schema]['properties'].values()), schema
print('PASS: 22 operations, parameter descriptions/examples, 7 action bodies, 3 decision bodies, field documentation, conditional required fields, status codes, anonymous auth')
