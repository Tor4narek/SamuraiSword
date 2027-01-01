import { useEffect, useState } from 'react';
import { Link } from '../../../app/shared/Link';

export function TableInvitation({ code }: { code: string }) {
  const [qr, setQr] = useState<{ code: string; src: string }>();
  const path = `/games/join/${code}`;
  const loopback = ['localhost', '127.0.0.1', '[::1]'].includes(location.hostname);
  useEffect(() => {
    let current = true;
    void import('qrcode')
      .then(({ default: generator }) =>
        generator.toDataURL(new URL(path, location.origin).href, {
          width: 256,
          margin: 4,
        }),
      )
      .then((src) => {
        if (current) setQr({ code, src });
      })
      .catch(() => {
        // The link and the manual code remain usable if the QR cannot be generated.
      });
    return () => {
      current = false;
    };
  }, [code, path]);
  return (
    <section className="table-invitation" aria-label="Приглашение">
      {qr?.code === code && (
        <img src={qr.src} width={192} height={192} alt="QR-код для подключения к комнате" />
      )}
      <div>
        <h2>Подключитесь с телефона</h2>
        <p>Отсканируйте QR-код или войдите по коду комнаты.</p>
        <Link className="text-link table-invitation__code" to={path}>
          {code}
        </Link>
        <p>Хост входит с телефона под тем же аккаунтом.</p>
        {loopback && (
          <p>
            Для подключения с телефона откройте стол на компьютере по адресу локальной сети, чтобы
            QR-код вёл на доступный адрес.
          </p>
        )}
      </div>
    </section>
  );
}
