<script lang="ts">
  // Förloppet för ett bakgrundsjobb: en <progress> med etikett, jobbets meddelande i en liveregion
  // (så att skärmläsare får höra förloppet) och "Avbryt" så länge jobbet pågår, utom för jobb som skickar
  // eller hämtar med Git (kanAvbrytas).
  import type { Jobb } from '../api';
  import { JOBBTEXT, TILLSTANDSTEXT, kanAvbrytas } from '../text';

  type Props = { jobb: Jobb; etikett?: string; onavbryt?: () => void };
  let { jobb, etikett, onavbryt }: Props = $props();

  const id = $props.id();
  const text = $derived(jobb.meddelande || (jobb.tillstand === 'pagar' ? (JOBBTEXT[jobb.typ] ?? '') : TILLSTANDSTEXT[jobb.tillstand]));
  // Utan andel är förloppet obestämt (ingen value).
  const varde = $derived(jobb.tillstand === 'klar' ? 1 : jobb.andel ?? undefined);
</script>

<div class="jobbrad">
  <label for="{id}-forlopp">{etikett ?? JOBBTEXT[jobb.typ] ?? 'Förlopp'}</label>
  <div class="rad">
    <progress id="{id}-forlopp" value={varde} max="1">{Math.round((varde ?? 0) * 100)} %</progress>
    {#if jobb.tillstand === 'pagar' && onavbryt && kanAvbrytas(jobb.typ)}
      <button type="button" class="knapp" onclick={onavbryt}>Avbryt</button>
    {/if}
  </div>
  <p class="meddelande" class:fel={jobb.tillstand === 'fel'} role={jobb.tillstand === 'fel' ? 'alert' : 'status'}>{text}</p>
</div>

<style>
  .jobbrad {
    display: flex;
    flex-direction: column;
    gap: 6px;
  }
  .rad {
    display: flex;
    align-items: center;
    gap: 12px;
  }
  progress {
    flex: 1;
    height: 14px;
    accent-color: var(--tema);
  }
  .meddelande {
    margin: 0;
    min-height: 1.5em;
    white-space: pre-line;
  }
  .meddelande.fel {
    color: var(--fel);
  }
</style>
