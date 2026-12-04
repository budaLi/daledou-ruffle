package com.tencent.QQPet.business.MustDone
{
   import com.tencent.QQPet.Managers.BaseController;
   import com.tencent.QQPet.control.ExternalControl;
   import flash.events.Event;
   import flash.events.MouseEvent;
   
   public class MustDoneControllor extends BaseController
   {
      public function MustDoneControllor(param1:uint)
      {
         super(param1);
      }
      
      override public function start(... rest) : void
      {
         ExternalControl.callFunction("mustdone");
      }
      
      override protected function onMouseClick(param1:MouseEvent) : void
      {
         super.onMouseClick(param1);
      }
      
      override public function showOver(param1:Event) : void
      {
         super.showOver(param1);
      }
      
      override public function destroy() : void
      {
         super.destroy();
      }
   }
}
