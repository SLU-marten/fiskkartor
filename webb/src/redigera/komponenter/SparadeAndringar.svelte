<script lang="ts">
  // Resultatet av "Börja om från deras version" (jobbet borja_om): mappen med kopiorna av de egna
  // ändringarna och filerna i den, eller att inget behövde sparas. Visas i Skicka-dialogen och i sidans
  // jobbrad när dialogen stängdes under jobbet.
  import type { BorjaOmResultat } from '../api';

  type Props = { resultat: BorjaOmResultat };
  let { resultat }: Props = $props();

  const namn = (sokvag: string) => sokvag.split(/[/\\]/).pop() ?? sokvag;
</script>

<div class="notis" role="status">
  {#if resultat.mapp && resultat.kopior.length > 0}
    <p>Dina egna ändringar är sparade i mappen <code>{resultat.mapp}</code>:</p>
    <ul>
      {#each resultat.kopior as k (k)}
        <li><code>{namn(k)}</code></li>
      {/each}
    </ul>
  {:else}
    <p>Inga egna ändringar behövde sparas.</p>
  {/if}
</div>

<style>
  p {
    margin: 0;
  }
  ul {
    margin: 0.25rem 0 0;
    padding-left: 1.25rem;
  }
  code {
    overflow-wrap: anywhere;
  }
</style>
