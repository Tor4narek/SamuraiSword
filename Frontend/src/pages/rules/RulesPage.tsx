import { RulesContent } from '../../app/RulesContent';
import { CardCatalog } from '../../features/cards/components/CardCatalog';
import { useRemote } from '../../app/runtime';
import { Loading } from '../../app/shared/Feedback';
import { Failure } from '../../app/shared/Feedback';
import { Header } from '../../app/layout/Header';

export function RulesPage() {
  const rules = useRemote('rules', (signal) =>
    fetch('/rules.txt', { signal }).then((r) => {
      if (!r.ok) throw Error();
      return r.text();
    }),
  );
  return (
    <>
      <Header />
      <main className="rules-landing">
        {rules.error ? (
          <Failure message={rules.error} retry={rules.reload} />
        ) : rules.data ? (
          <RulesContent text={rules.data} />
        ) : (
          <Loading />
        )}
        <CardCatalog supportedOnly />
      </main>
    </>
  );
}
