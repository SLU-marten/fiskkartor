<script lang="ts">
  // Statusen som en pille. Texten är statusen: färgen är bara ett stöd (Ändrad och Inte skickad har
  // notisgult, Fel i raden rött, Utkast tema-kant), så ingen status går på färg ensam.
  import type { Status } from '../api';
  import { STATUSTEXT } from '../text';

  type Props = { status: Status };
  let { status }: Props = $props();
</script>

<span class="status {status}">{STATUSTEXT[status]}</span>

<style>
  .status {
    display: inline-flex;
    align-items: center;
    min-height: 26px;
    padding: 0 10px;
    border: 1px solid var(--linje);
    border-radius: 13px;
    background: var(--yta);
    color: var(--dampad);
    font-size: 0.875rem;
    white-space: nowrap;
  }
  .andrad,
  .inte_skickad {
    border-color: var(--notis-kant);
    background: var(--notis);
    color: var(--text);
  }
  .fel {
    border-color: var(--fel);
    background: var(--fel-yta);
    color: var(--fel);
  }
  .utkast {
    border-color: var(--tema);
    color: var(--tema);
  }
  .dold {
    background: var(--mjuk);
  }
  .kontrolleras {
    font-style: italic;
  }
</style>
