import { Button } from '../../shared/ui/index';
import { gamesApi } from '../../features/game/api/gameApi';
import { navigate, useRemote } from '../../app/runtime';
import { Loading } from '../../app/shared/Feedback';
import { Failure } from '../../app/shared/Feedback';
import { PageLayout } from '../../app/layout/PageLayout';
import { roleNames } from '../../app/results/labels';
import { teamNames } from '../../app/results/labels';

export function ResultPage({ id }: { id: number }) {
  const result = useRemote(`result-${id}`, (signal) => gamesApi.result(id, signal));
  return (
    <PageLayout title="Результат партии">
      {result.error ? (
        <Failure message={result.error} retry={result.reload} />
      ) : !result.data ? (
        <Loading />
      ) : (
        <>
          <section className="result-hero">
            <span>Победила команда</span>
            <h2>{teamNames[result.data.winnerTeam] ?? result.data.winnerTeam}</h2>
            <p>
              {result.data.reason === 'honor_depleted'
                ? 'У одного из игроков закончилась честь.'
                : `Причина завершения: ${result.data.reason}`}
            </p>
          </section>
          <div className="team-scores">
            {result.data.teamScores.map((team) => (
              <div className="panel" key={team.team}>
                <h3>{teamNames[team.team] ?? team.team}</h3>
                <strong>{team.score}</strong>
                {team.penalty !== 0 && <p>Штраф команды: {team.penalty}</p>}
              </div>
            ))}
          </div>
          <div className="app-table-wrap">
            <table className="app-table">
              <caption>Очки участников · честь × множитель</caption>
              <thead>
                <tr>
                  <th>Игрок</th>
                  <th>Роль</th>
                  <th>Честь</th>
                  <th>Множитель</th>
                  <th>Очки</th>
                </tr>
              </thead>
              <tbody>
                {result.data.players.map((p) => (
                  <tr key={p.playerId}>
                    <td>{p.name}</td>
                    <td>{roleNames[p.role]}</td>
                    <td>{p.honorTokens}</td>
                    <td>×{p.roleMultiplier}</td>
                    <td>{p.score}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <p className="app-subtitle">
            Итог команды может включать штраф −3 за потерю последней чести от союзника. Победитель и
            итоговые очки рассчитаны сервером.
          </p>
          <div className="app-actions">
            <Button onClick={() => navigate('/games')}>К играм</Button>
            <Button onClick={() => navigate('/history')}>История</Button>
          </div>
        </>
      )}
    </PageLayout>
  );
}
