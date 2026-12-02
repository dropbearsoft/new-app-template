package com.example.myapp

import android.app.Application
import org.koin.android.ext.koin.androidContext
import org.koin.core.context.startKoin

/** Starts Koin with [appModule] once per process. */
class MyApplication : Application() {
    /** Initializes dependency injection before any Activity is created. */
    override fun onCreate() {
        super.onCreate()
        startKoin {
            androidContext(this@MyApplication)
            modules(appModule)
        }
    }
}
