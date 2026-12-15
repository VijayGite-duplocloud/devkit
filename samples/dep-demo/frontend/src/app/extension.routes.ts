import { Routes } from '@angular/router';
import { DepDemoComponent } from './dep-demo.component';

// What the host lazy-loads (manifest frontend.remote.exposedModule = './Extension'). The export must be named Extension.
export const Extension: Routes = [{ path: '', component: DepDemoComponent }];
