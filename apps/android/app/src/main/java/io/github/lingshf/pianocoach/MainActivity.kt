package io.github.lingshf.pianocoach

import android.content.pm.PackageManager
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.core.content.ContextCompat
import io.github.lingshf.pianocoach.input.MidiInput
import io.github.lingshf.pianocoach.ui.AppViewModel
import io.github.lingshf.pianocoach.ui.PianoCoachApp

class MainActivity : ComponentActivity() {
    private val vm: AppViewModel by viewModels()
    private var pendingGranted: (() -> Unit)? = null

    private val permissions =
        registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { result ->
            if (result.values.all { it }) pendingGranted?.invoke() else vm.bluetoothDenied()
            pendingGranted = null
        }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            PianoCoachApp(vm) { onGranted ->
                val needed =
                    MidiInput.bluetoothPermissions().filter {
                        ContextCompat.checkSelfPermission(this, it) != PackageManager.PERMISSION_GRANTED
                    }
                if (needed.isEmpty()) {
                    onGranted()
                } else {
                    pendingGranted = onGranted
                    permissions.launch(needed.toTypedArray())
                }
            }
        }
    }

    override fun onStop() {
        super.onStop()
        // Leaving the app stops the demo and releases every note on the piano (AN14).
        if (!isChangingConfigurations) vm.core.onBackground()
    }
}
