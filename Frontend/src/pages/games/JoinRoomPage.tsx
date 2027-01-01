import { PageLayout } from '../../app/layout/PageLayout';
import { navigate, useCommand } from '../../app/runtime';
import { Message } from '../../app/shared/Feedback';
import { roomsApi } from '../../features/rooms/api/roomsApi';
import { JoinByCodeForm } from '../../features/rooms/components/RoomForms';

export function JoinRoomPage({ code }: { code?: string }) {
  const command = useCommand();
  const join = async (joinCode: string) => {
    const room = await command.run(() => roomsApi.joinByCode(joinCode));
    if (!room) return;
    const page =
      room.mode === 'shared_table' ? '/controller' : room.status === 'active' ? '' : '/lobby';
    navigate(`/games/${room.gameId}${page}`, true);
  };
  return (
    <PageLayout title="Войти по коду">
      <JoinByCodeForm
        initialCode={code}
        submitLabel="Присоединиться"
        loading={command.busy}
        onFind={(value) => void join(value)}
      />
      {command.error && <Message error>{command.error}</Message>}
    </PageLayout>
  );
}
