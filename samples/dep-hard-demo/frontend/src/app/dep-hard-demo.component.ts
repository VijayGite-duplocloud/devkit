import { Component } from '@angular/core';

// A fixture page: it exists so the agent loads and shows who it is. Dependencies are declared in the console, not here.
@Component({
  selector: 'sm-dep-hard-demo',
  template: `
    <div class="card"><div class="card-body">
      <h4>Dependency Hard Demo</h4>
      <p>This is the sample agent <code>duplo.samples.dep-hard-demo</code>. It has no features of its own.</p>
    </div></div>
  `,
})
export class DepHardDemoComponent {}
