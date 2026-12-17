package com.fitlog.fitlog

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator

/**
 * 휴식 종료 소리·진동(채널 `fitlog/rest_alarm`).
 * 알림 채널 소리는 진동·무음 모드에서 기기가 막을 수 있어, 끝나는 시각에 앱이 직접 낸다.
 *  - 이어폰(유선·블루투스)이 연결돼 있으면: 벨소리 모드와 상관없이 이어폰으로(미디어 음량) 소리.
 *  - 이어폰이 없으면: 벨소리 모드면 소리, 진동·무음 모드면 "무음·진동에서도 울리기"를 켠 경우에만 알람 음량으로 소리.
 *  - 진동은 항상(기기 무음 모드 제외).
 */
object RestAlarm {
    private const val REQUEST = 7010
    private const val EXTRA_SOUND = "sound"
    private const val EXTRA_ALARM = "alarmStream"

    private fun pending(ctx: Context, sound: String?, alarmStream: Boolean): PendingIntent {
        val i = Intent(ctx, RestAlarmReceiver::class.java)
            .putExtra(EXTRA_SOUND, sound ?: "device")
            .putExtra(EXTRA_ALARM, alarmStream)
        return PendingIntent.getBroadcast(
            ctx, REQUEST, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    fun schedule(ctx: Context, atMs: Long, sound: String?, alarmStream: Boolean) {
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pi = pending(ctx, sound, alarmStream)
        try {
            val exact = Build.VERSION.SDK_INT < 31 || am.canScheduleExactAlarms()
            if (exact) {
                am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMs, pi)
            } else {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMs, pi)
            }
        } catch (e: SecurityException) {
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMs, pi)
        }
    }

    fun cancel(ctx: Context) {
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        am.cancel(pending(ctx, null, true))
    }

    fun headsetConnected(ctx: Context): Boolean {
        val am = ctx.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val types = mutableSetOf(
            AudioDeviceInfo.TYPE_WIRED_HEADSET,
            AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
            AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
            AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
            AudioDeviceInfo.TYPE_USB_HEADSET,
        )
        if (Build.VERSION.SDK_INT >= 28) types.add(AudioDeviceInfo.TYPE_HEARING_AID)
        if (Build.VERSION.SDK_INT >= 31) types.add(AudioDeviceInfo.TYPE_BLE_HEADSET)
        return try {
            am.getDevices(AudioManager.GET_DEVICES_OUTPUTS).any { it.type in types }
        } catch (e: Exception) {
            false
        }
    }

    /** 지금 소리·진동을 낸다. 끝나면 [done]을 한 번 부른다. 결과 설명 문자열을 돌려준다(진단용). */
    fun fire(ctx: Context, sound: String?, alarmStream: Boolean, done: () -> Unit): String {
        val am = ctx.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val ringer = am.ringerMode
        val headset = headsetConnected(ctx)

        var vibrated = false
        if (ringer != AudioManager.RINGER_MODE_SILENT || alarmStream) {
            vibrated = vibrate(ctx)
        }

        val usage: Int? = when {
            sound == "silent" -> null
            headset -> AudioAttributes.USAGE_MEDIA
            ringer == AudioManager.RINGER_MODE_NORMAL -> AudioAttributes.USAGE_NOTIFICATION
            alarmStream -> AudioAttributes.USAGE_ALARM
            else -> null
        }
        val summary = "headset=$headset ringer=$ringer usage=${usage ?: "none"} vibrated=$vibrated"
        if (usage == null) {
            done()
            return summary
        }

        val handler = Handler(Looper.getMainLooper())
        var finished = false
        var player: MediaPlayer? = null
        fun finish() {
            if (finished) return
            finished = true
            try {
                player?.release()
            } catch (e: Exception) {
            }
            done()
        }
        try {
            val uri: Uri = when (sound) {
                "beep" -> rawUri(ctx, R.raw.rest_beep)
                "bell" -> rawUri(ctx, R.raw.rest_bell)
                "chime" -> rawUri(ctx, R.raw.rest_chime)
                else -> RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
                    ?: rawUri(ctx, R.raw.rest_beep)
            }
            val p = MediaPlayer()
            player = p
            p.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(usage)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
            )
            p.setDataSource(ctx, uri)
            p.setOnCompletionListener { finish() }
            p.setOnErrorListener { _, _, _ ->
                finish()
                true
            }
            p.prepare()
            p.start()
            // 수신기 실행 시간(약 10초) 안에 반드시 끝낸다.
            handler.postDelayed({ finish() }, 7000)
        } catch (e: Exception) {
            finish()
            return "$summary error=${e.javaClass.simpleName}"
        }
        return summary
    }

    private fun rawUri(ctx: Context, id: Int): Uri = Uri.parse("android.resource://${ctx.packageName}/$id")

    @Suppress("DEPRECATION")
    private fun vibrate(ctx: Context): Boolean {
        return try {
            val v = ctx.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator ?: return false
            if (!v.hasVibrator()) return false
            val effect = VibrationEffect.createWaveform(longArrayOf(0, 400, 200, 400, 200, 400), -1)
            // 백그라운드에서도 울리도록 알람 용도로 표시한다.
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            v.vibrate(effect, attrs)
            true
        } catch (e: Exception) {
            false
        }
    }

    fun fromIntent(ctx: Context, intent: Intent, done: () -> Unit) {
        fire(ctx, intent.getStringExtra(EXTRA_SOUND), intent.getBooleanExtra(EXTRA_ALARM, true), done)
    }
}

class RestAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val result = goAsync()
        try {
            RestAlarm.fromIntent(context.applicationContext, intent) {
                try {
                    result.finish()
                } catch (e: Exception) {
                }
            }
        } catch (e: Exception) {
            result.finish()
        }
    }
}
