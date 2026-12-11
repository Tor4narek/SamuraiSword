import { useEffect, useRef } from 'react';

export function useDecisionSound(decisionId: number | null, enabled: boolean) {
  const previousDecision = useRef<number | null>(null);

  useEffect(() => {
    if (
      decisionId !== null &&
      previousDecision.current !== decisionId &&
      enabled &&
      navigator.userActivation?.hasBeenActive
    ) {
      try {
        const audio = new AudioContext();
        const oscillator = audio.createOscillator();
        const gain = audio.createGain();
        oscillator.connect(gain);
        gain.connect(audio.destination);
        oscillator.frequency.value = 660;
        gain.gain.setValueAtTime(0.035, audio.currentTime);
        gain.gain.exponentialRampToValueAtTime(0.001, audio.currentTime + 0.18);
        oscillator.start();
        oscillator.stop(audio.currentTime + 0.18);
        oscillator.onended = () => void audio.close();
      } catch {
        // Keep the visual decision prompt usable when the browser blocks audio.
      }
    }
    previousDecision.current = decisionId;
  }, [decisionId, enabled]);
}
