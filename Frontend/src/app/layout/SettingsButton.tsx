import { useEffect, useState } from 'react';
import { Settings } from 'lucide-react';
import { Button, Checkbox, IconButton } from '../../shared/ui/index';
import { Dialog, DialogFooter } from '../../shared/ui/Dialog';

export function SettingsButton() {
  const [open, setOpen] = useState(false),
    [sound, setSound] = useState(localStorage.getItem('samurai.sound') === 'true'),
    [motion, setMotion] = useState(localStorage.getItem('samurai.reducedMotion') === 'true');
  useEffect(() => {
    const interrupt = () => setOpen(false);
    window.addEventListener('samurai:interrupt', interrupt);
    return () => window.removeEventListener('samurai:interrupt', interrupt);
  }, []);
  return (
    <>
      <IconButton
        icon={Settings}
        label="Настройки"
        onClick={() => {
          setSound(localStorage.getItem('samurai.sound') === 'true');
          setMotion(localStorage.getItem('samurai.reducedMotion') === 'true');
          setOpen(true);
        }}
      />
      <Dialog open={open} title="Настройки" onClose={() => setOpen(false)}>
        <Checkbox checked={sound} onChange={setSound}>
          Звук уведомления об ответе
        </Checkbox>
        <Checkbox checked={motion} onChange={setMotion}>
          Уменьшить анимации
        </Checkbox>
        <DialogFooter>
          <Button onClick={() => setOpen(false)}>Отмена</Button>
          <Button
            variant="primary"
            onClick={() => {
              localStorage.setItem('samurai.sound', String(sound));
              localStorage.setItem('samurai.reducedMotion', String(motion));
              document.documentElement.dataset.reducedMotion = String(motion);
              setOpen(false);
            }}
          >
            Сохранить
          </Button>
        </DialogFooter>
      </Dialog>
    </>
  );
}
